// Usage, limits and health for the Operations tab. Reads records only, and only
// those the user may see. Budgets count every run, see AIUsageBudget.
public with sharing class AIOperationsService {
  // Averages need whole records, so they use the latest ones only.
  public static final Integer STEP_SAMPLE = 100, BUILD_SAMPLE = 20;
  @TestVisible
  private static Integer buildRows = 50,
    stepRows = 100;
  private static final String RECOVERY = 'AgentOps workflow reconciliation';
  private static final Map<String, String> ORG_LIMITS = new Map<String, String>{
    'ContentPublicationLimit' => 'Files saved, last 24 hours',
    'DailyAsyncApexExecutions' => 'Background jobs, last 24 hours',
    'DailyApiRequests' => 'API requests, last 24 hours',
    'DataStorageMB' => 'Record storage (MB)',
    'FileStorageMB' => 'File storage (MB)'
  };
  private static final Pattern REUSED = Pattern.compile(
    ' (\\d{1,9}) reused input$'
  );
  // The part of Tool_Trace__c that is needed here.
  private class Trace {
    Integer rounds, calls, lastEstimatedInput, reservedOutputTokens;
    Boolean limited;
    List<String> events;
  }
  private class Sample {
    Integer timed = 0, requests = 0, calls = 0, largest = 0;
    Long milliseconds = 0, input = 0, reused = 0;
    Long reusedPercent() {
      return input == 0 ? null : (reused * 100) / input;
    }
  }

  public static Map<String, Object> overview(
    Integer days,
    Boolean largestFirst
  ) {
    if (!new Set<Integer>{ 7, 30, 90 }.contains(days))
      throw new AIExecutionContext.ExecutionException(
        'Choose 7, 30 or 90 days.'
      );
    Date first = Date.today().addDays(1 - days);
    Datetime since = Datetime.newInstance(first, Time.newInstance(0, 0, 0, 0));
    return new Map<String, Object>{
      'warnPercent' => AIUsageBudget.WARN_PERCENT,
      'budgets' => budgets(),
      'limits' => orgLimits(),
      'health' => health(),
      'builds' => builds(since),
      'runs' => runs(since, largestFirst == true),
      'agents' => agents(since),
      'days' => daily(first, since),
      'problems' => problems(since),
      'stepLimits' => new Map<String, Object>{
        'request' => AIContextBudget.WINDOW,
        'requests' => AIToolLoop.MAX_ROUNDS,
        'calls' => AIToolLoop.MAX_CALLS,
        'sample' => STEP_SAMPLE
      }
    };
  }

  private static List<Object> budgets() {
    List<AI_Project__c> projects = [
      SELECT Id, Name
      FROM AI_Project__c
      WITH USER_MODE
      ORDER BY Name
      LIMIT 50
    ];
    Set<Id> ids = new Map<Id, AI_Project__c>(projects).keySet();
    Map<Id, AIUsageBudget.Usage> months = AIUsageBudget.read(ids);
    Map<Id, Decimal> averages = new Map<Id, Decimal>();
    for (AggregateResult row : [
      SELECT Requirement__r.Project__c project, AVG(Total_Tokens__c) tokens
      FROM AI_Run__c
      WHERE
        Requirement__r.Project__c IN :ids
        AND Status__c = 'Completed'
        AND Started_At__c = LAST_N_DAYS:90
      WITH USER_MODE
      GROUP BY Requirement__r.Project__c
    ])
      averages.put((Id) row.get('project'), (Decimal) row.get('tokens'));
    List<Object> result = new List<Object>();
    for (AI_Project__c p : projects) {
      AIUsageBudget.Usage month = months.get(p.Id);
      Decimal average = averages.get(p.Id);
      result.add(
        new Map<String, Object>{
          'id' => p.Id,
          'name' => p.Name,
          'used' => month?.used,
          'allowed' => month?.allowed,
          'buildsLeft' => month == null ||
            average == null ||
            average <= 0
            ? null
            : (month.remaining() / average).round(System.RoundingMode.DOWN)
        }
      );
    }
    return result;
  }

  private static List<Object> orgLimits() {
    Map<String, System.OrgLimit> all = OrgLimits.getMap();
    List<Object> result = new List<Object>();
    for (String key : ORG_LIMITS.keySet()) {
      System.OrgLimit item = all.get(key);
      if (item != null && item.getLimit() > 0)
        result.add(
          new Map<String, Object>{
            'key' => key,
            'label' => ORG_LIMITS.get(key),
            'used' => item.getValue(),
            'allowed' => item.getLimit()
          }
        );
    }
    return result;
  }

  private static Map<String, Object> health() {
    Datetime hourAgo = System.now().addHours(-1);
    return new Map<String, Object>{
      'working' => [
        SELECT COUNT()
        FROM AI_Run__c
        WHERE Status__c = 'In Progress'
        WITH USER_MODE
      ],
      'approvals' => [
        SELECT COUNT()
        FROM AI_Run__c
        WHERE Status__c = 'Waiting for Approval'
        WITH USER_MODE
      ],
      'stalled' => [
        SELECT COUNT()
        FROM AI_Run__c
        WHERE
          Status__c = 'In Progress'
          AND Last_Activity__c < :hourAgo
          AND (Next_Execution_At__c = NULL
          OR Next_Execution_At__c < :hourAgo)
        WITH USER_MODE
      ],
      'recovery' => [
        SELECT COUNT()
        FROM CronTrigger
        WHERE
          CronJobDetail.Name = :RECOVERY
          AND State NOT IN ('DELETED', 'COMPLETE', 'ERROR', 'PAUSED')
      ] > 0
    };
  }

  private static Map<String, Object> builds(Datetime since) {
    Integer total = 0, completed = 0, finished = 0;
    Decimal tokens = 0, completedTokens = 0;
    for (AggregateResult row : [
      SELECT Status__c status, COUNT(Id) quantity, SUM(Total_Tokens__c) tokens
      FROM AI_Run__c
      WHERE
        Workflow__c != NULL
        AND Status__c != NULL
        AND Started_At__c >= :since
      WITH USER_MODE
      GROUP BY Status__c
    ]) {
      String status = (String) row.get('status');
      Integer quantity = (Integer) row.get('quantity');
      Decimal used = (Decimal) row.get('tokens') ?? 0;
      total += quantity;
      tokens += used;
      if (status != 'In Progress' && status != 'Waiting for Approval')
        finished += quantity;
      if (status == 'Completed') {
        completed = quantity;
        completedTokens = used;
      }
    }
    return new Map<String, Object>{
      'total' => total,
      'finished' => finished,
      'completed' => completed,
      'tokens' => tokens,
      'average' => completed == 0
        ? null
        : (completedTokens / completed).round(),
      'seconds' => workSeconds(since),
      'sample' => BUILD_SAMPLE
    };
  }
  private static Integer workSeconds(Datetime since) {
    List<AI_Run__c> latest = [
      SELECT Id, Started_At__c, Completed_At__c
      FROM AI_Run__c
      WHERE
        Workflow__c != NULL
        AND Status__c = 'Completed'
        AND Started_At__c >= :since
        AND Completed_At__c != NULL
      WITH USER_MODE
      ORDER BY Completed_At__c DESC
      LIMIT :BUILD_SAMPLE
    ];
    if (latest.isEmpty())
      return null;
    Map<Id, Long> waits = waits(latest);
    Long spent = 0;
    for (AI_Run__c r : latest)
      spent += work(r, waits);
    return Integer.valueOf(spent / 1000 / latest.size());
  }
  // A build that has not ended counts until now.
  private static Long ended(AI_Run__c r) {
    return (r.Completed_At__c ?? System.now()).getTime();
  }
  // From start to end, without the time a person took to approve.
  private static Long work(AI_Run__c r, Map<Id, Long> waits) {
    return Math.max(
      0L,
      ended(r) - r.Started_At__c.getTime() - (waits.get(r.Id) ?? 0L)
    );
  }
  // Milliseconds that each build waited for approvals.
  private static Map<Id, Long> waits(List<AI_Run__c> builds) {
    Map<Id, AI_Run__c> byId = new Map<Id, AI_Run__c>(builds);
    Map<Id, Long> result = new Map<Id, Long>();
    for (AI_Step_Run__c s : [
      SELECT Run__c, Started_At__c, Completed_At__c
      FROM AI_Step_Run__c
      WHERE
        Run__c IN :byId.keySet()
        AND Node_Type__c = 'approval'
        AND Started_At__c != NULL
      WITH USER_MODE
    ]) {
      Long until = s.Completed_At__c?.getTime() ?? ended(byId.get(s.Run__c));
      result.put(
        s.Run__c,
        (result.get(s.Run__c) ?? 0L) +
        Math.max(0L, until - s.Started_At__c.getTime())
      );
    }
    return result;
  }

  // The builds of the period, each with its own numbers.
  private static Map<String, Object> runs(
    Datetime since,
    Boolean largestFirst
  ) {
    Integer fetch = buildRows + 1;
    List<AI_Run__c> found = largestFirst
      ? [
          SELECT
            Id,
            Name,
            Requirement__r.Name,
            Status__c,
            Started_At__c,
            Completed_At__c,
            Total_Tokens__c,
            Max_Tokens__c
          FROM AI_Run__c
          WHERE
            Workflow__c != NULL
            AND Status__c != NULL
            AND Started_At__c >= :since
          WITH USER_MODE
          ORDER BY Total_Tokens__c DESC NULLS LAST, Started_At__c DESC
          LIMIT :fetch
        ]
      : [
          SELECT
            Id,
            Name,
            Requirement__r.Name,
            Status__c,
            Started_At__c,
            Completed_At__c,
            Total_Tokens__c,
            Max_Tokens__c
          FROM AI_Run__c
          WHERE
            Workflow__c != NULL
            AND Status__c != NULL
            AND Started_At__c >= :since
          WITH USER_MODE
          ORDER BY Started_At__c DESC, Id DESC
          LIMIT :fetch
        ];
    Boolean more = found.size() > buildRows;
    if (more)
      found.remove(buildRows);
    Map<Id, Long> waits = waits(found);
    Map<Id, Integer> agentSteps = new Map<Id, Integer>();
    Map<Id, Integer> failed = new Map<Id, Integer>();
    for (AggregateResult a : [
      SELECT Run__c run, Node_Type__c type, Status__c status, COUNT(Id) quantity
      FROM AI_Step_Run__c
      WHERE Run__c IN :found
      WITH USER_MODE
      GROUP BY Run__c, Node_Type__c, Status__c
    ]) {
      Id run = (Id) a.get('run');
      Integer quantity = (Integer) a.get('quantity');
      if (a.get('type') == 'agent')
        agentSteps.put(run, (agentSteps.get(run) ?? 0) + quantity);
      if (a.get('status') == 'Failed')
        failed.put(run, (failed.get(run) ?? 0) + quantity);
    }
    List<Object> rows = new List<Object>();
    for (AI_Run__c r : found)
      rows.add(
        new Map<String, Object>{
          'id' => r.Id,
          'run' => r.Name,
          'name' => r.Requirement__r?.Name ?? r.Name,
          'status' => r.Status__c,
          'started' => r.Started_At__c,
          'tokens' => r.Total_Tokens__c ?? 0,
          'allowed' => r.Max_Tokens__c,
          'seconds' => work(r, waits) / 1000,
          'waited' => (waits.get(r.Id) ?? 0L) / 1000,
          'agentSteps' => agentSteps.get(r.Id) ?? 0,
          'failed' => failed.get(r.Id) ?? 0
        }
      );
    return new Map<String, Object>{ 'rows' => rows, 'more' => more };
  }

  // Every step of one build. The first and last step do no work.
  public static Map<String, Object> build(Id runId) {
    AI_Run__c r = [
      SELECT Id, Completed_At__c
      FROM AI_Run__c
      WHERE Id = :runId AND Workflow__c != NULL AND Status__c != NULL
      WITH USER_MODE
    ];
    Integer fetch = stepRows + 1;
    List<Object> steps = new List<Object>();
    Boolean more = false;
    for (AI_Step_Run__c step : [
      SELECT
        Id,
        Agent__c,
        Agent__r.Name,
        Agent__r.Agent_Key__c,
        Node_Key__c,
        Node_Type__c,
        Attempt_Number__c,
        Status__c,
        Error_Code__c,
        Started_At__c,
        Completed_At__c,
        Input_Tokens__c,
        Output_Tokens__c,
        Total_Tokens__c,
        Tool_Trace__c
      FROM AI_Step_Run__c
      WHERE Run__c = :runId AND Node_Type__c NOT IN ('start', 'end')
      WITH USER_MODE
      ORDER BY Sequence__c, Attempt_Number__c
      LIMIT :fetch
    ]) {
      if (steps.size() == stepRows) {
        more = true;
        break;
      }
      Map<String, Object> row = new Map<String, Object>{
        'id' => step.Id,
        'type' => step.Node_Type__c,
        'node' => step.Node_Key__c,
        'agent' => step.Agent__r?.Name,
        'key' => step.Agent__r?.Agent_Key__c,
        'attempt' => step.Attempt_Number__c,
        'status' => step.Status__c,
        'code' => step.Error_Code__c,
        'seconds' => step.Started_At__c == null
          ? null
          : ((step.Completed_At__c?.getTime() ?? ended(r)) -
            step.Started_At__c.getTime()) / 1000,
        'input' => step.Input_Tokens__c ?? 0,
        'output' => step.Output_Tokens__c ?? 0,
        'tokens' => step.Total_Tokens__c ?? 0
      };
      if (step.Node_Type__c == 'agent') {
        Sample s = new Sample();
        read(s, step);
        row.put('reusedPercent', s.reusedPercent());
        // Zero means that the step kept no record of its requests.
        row.put('requests', s.requests == 0 ? null : s.requests);
        row.put('calls', s.requests == 0 ? null : s.calls);
      }
      steps.add(row);
    }
    return new Map<String, Object>{ 'steps' => steps, 'more' => more };
  }

  private static List<Object> agents(Datetime since) {
    Map<Id, Map<String, Object>> rows = new Map<Id, Map<String, Object>>();
    for (AI_Agent__c a : [
      SELECT
        Id,
        Name,
        Agent_Key__c,
        Model__c,
        Max_Output_Tokens__c,
        Is_Active__c
      FROM AI_Agent__c
      WITH USER_MODE
      ORDER BY CreatedDate, Name
      LIMIT 200
    ]) {
      AgentExecutionService.resolveDefaults(a);
      rows.put(a.Id, row(a.Id, a.Name, a.Agent_Key__c, a.Model__c));
      rows.get(a.Id).put('active', a.Is_Active__c);
    }
    for (AggregateResult r : [
      SELECT
        Agent__c agent,
        Status__c status,
        COUNT(Id) quantity,
        SUM(Total_Tokens__c) tokens
      FROM AI_Step_Run__c
      WHERE
        Node_Type__c = 'agent'
        AND Run__r.Workflow__c != NULL
        AND Started_At__c >= :since
      WITH USER_MODE
      GROUP BY Agent__c, Status__c
    ]) {
      Id key = (Id) r.get('agent');
      // The agent of an old step can be deleted. Its tokens still count.
      if (!rows.containsKey(key))
        rows.put(key, row(key, 'Deleted agent', null, null));
      Map<String, Object> target = rows.get(key);
      Integer quantity = (Integer) r.get('quantity');
      target.put('steps', (Integer) target.get('steps') + quantity);
      target.put(
        'tokens',
        (Decimal) target.get('tokens') + ((Decimal) r.get('tokens') ?? 0)
      );
      if (r.get('status') == 'Failed')
        target.put('failed', quantity);
    }
    Map<Id, Sample> samples = sample(since);
    List<Object> result = new List<Object>();
    for (Id key : rows.keySet()) {
      Map<String, Object> target = rows.get(key);
      if (target.get('active') != true && target.get('steps') == 0)
        continue;
      Sample s = samples.get(key);
      if (s != null) {
        target.put(
          'seconds',
          s.timed == 0 ? null : s.milliseconds / 1000 / s.timed
        );
        target.put('reusedPercent', s.reusedPercent());
        target.put('request', s.largest);
        target.put('requests', s.requests);
        target.put('calls', s.calls);
      }
      result.add(target);
    }
    return result;
  }
  private static Map<String, Object> row(
    Id agent,
    String name,
    String key,
    String model
  ) {
    return new Map<String, Object>{
      'id' => agent ?? 'deleted',
      'name' => name,
      'key' => key,
      'model' => model,
      'steps' => 0,
      'failed' => 0,
      'tokens' => 0.0
    };
  }
  private static Map<Id, Sample> sample(Datetime since) {
    Map<Id, Sample> result = new Map<Id, Sample>();
    for (AI_Step_Run__c step : [
      SELECT
        Agent__c,
        Started_At__c,
        Completed_At__c,
        Input_Tokens__c,
        Tool_Trace__c
      FROM AI_Step_Run__c
      WHERE
        Node_Type__c = 'agent'
        AND Run__r.Workflow__c != NULL
        AND Started_At__c >= :since
        AND Completed_At__c != NULL
      WITH USER_MODE
      ORDER BY Started_At__c DESC
      LIMIT :STEP_SAMPLE
    ]) {
      if (!result.containsKey(step.Agent__c))
        result.put(step.Agent__c, new Sample());
      Sample s = result.get(step.Agent__c);
      s.timed++;
      s.milliseconds +=
        step.Completed_At__c.getTime() - step.Started_At__c.getTime();
      read(s, step);
    }
    return result;
  }
  private static void read(Sample s, AI_Step_Run__c step) {
    if (String.isBlank(step.Tool_Trace__c))
      return;
    Trace t;
    try {
      t = (Trace) JSON.deserialize(step.Tool_Trace__c, Trace.class);
    } catch (JSONException ignored) {
      // One unreadable trace must not hide the numbers of all agents.
      return;
    }
    s.requests = Math.max(s.requests, t.rounds ?? 0);
    s.calls = Math.max(s.calls, t.calls ?? 0);
    s.largest = Math.max(
      s.largest,
      (t.lastEstimatedInput ?? 0) + (t.reservedOutputTokens ?? 0)
    );
    // A shortened trace has lost the lines that hold the reused input.
    if (t.limited == true || t.events == null)
      return;
    s.input += (step.Input_Tokens__c ?? 0).longValue();
    for (String line : t.events) {
      Matcher found = REUSED.matcher(line);
      if (found.find())
        s.reused += Long.valueOf(found.group(1));
    }
  }

  // Every day of the period in the time zone of the user, also the empty ones.
  private static List<Object> daily(Date first, Datetime since) {
    Map<Date, Map<String, Decimal>> found = new Map<Date, Map<String, Decimal>>();
    for (AggregateResult r : [
      SELECT
        DAY_ONLY(convertTimezone(Started_At__c)) day,
        Agent__c agent,
        SUM(Total_Tokens__c) tokens
      FROM AI_Step_Run__c
      WHERE
        Node_Type__c = 'agent'
        AND Run__r.Workflow__c != NULL
        AND Started_At__c >= :since
      WITH USER_MODE
      GROUP BY DAY_ONLY(convertTimezone(Started_At__c)), Agent__c
    ]) {
      Date day = (Date) r.get('day');
      if (!found.containsKey(day))
        found.put(day, new Map<String, Decimal>());
      found.get(day)
        .put(
          (String) r.get('agent') ?? 'deleted',
          (Decimal) r.get('tokens') ?? 0
        );
    }
    List<Object> result = new List<Object>();
    for (Date day = first; day <= Date.today(); day = day.addDays(1))
      result.add(
        new Map<String, Object>{
          'day' => String.valueOf(day),
          'agents' => found.get(day) ?? new Map<String, Decimal>()
        }
      );
    return result;
  }

  private static List<Object> problems(Datetime since) {
    List<Object> result = new List<Object>();
    for (AggregateResult r : [
      SELECT
        Error_Code__c code,
        COUNT(Id) quantity,
        COUNT_DISTINCT(Run__c) runs,
        MAX(Started_At__c) latest
      FROM AI_Step_Run__c
      WHERE
        Status__c = 'Failed'
        AND Run__r.Workflow__c != NULL
        AND Started_At__c >= :since
      WITH USER_MODE
      GROUP BY Error_Code__c
      ORDER BY COUNT(Id) DESC
      LIMIT 10
    ])
      result.add(
        new Map<String, Object>{
          'code' => (String) r.get('code') ?? 'No code',
          'steps' => r.get('quantity'),
          'builds' => r.get('runs'),
          'latest' => r.get('latest')
        }
      );
    return result;
  }
}
