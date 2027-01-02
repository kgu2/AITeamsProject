// Plain-language view of the existing requirement, run and approval services
// for people who do not configure AgentOps. It adds no execution path.
public with sharing class AIBuildService {
  public class BuildException extends Exception {
  }
  private static final Map<String, String> ROLE_PHASES = new Map<String, String>{
    'Business Analyst' => 'Understand',
    'Solution Architect' => 'Design',
    'Developer' => 'Build',
    'QA Engineer' => 'Check',
    'Code Reviewer' => 'Review'
  };
  private static final Map<String, String> RESULT_TITLES = new Map<String, String>{
    'Understand' => 'What we understood',
    'Design' => 'Solution design',
    'Build' => 'Code changes',
    'Check' => 'Quality check',
    'Review' => 'Code review'
  };

  private static Map<String, Id> published(List<AI_Project__c> projects) {
    Set<String> keys = new Set<String>();
    for (AI_Project__c p : projects)
      keys.add(p.Build_Workflow_Key__c);
    Map<String, Id> result = new Map<String, Id>();
    for (AI_Workflow__c w : [
      SELECT Id, Workflow_Key__c
      FROM AI_Workflow__c
      WHERE
        Workflow_Key__c IN :keys
        AND Is_Active__c = TRUE
        AND Status__c = 'Published'
      WITH USER_MODE
      ORDER BY Version__c
    ])
      result.put(w.Workflow_Key__c.toLowerCase(), w.Id);
    return result;
  }
  private static String problem(
    AI_Project__c p,
    Map<String, Id> workflows,
    AIUsageBudget.Usage month
  ) {
    if (!workflows.containsKey(p.Build_Workflow_Key__c.toLowerCase()))
      return 'The workflow for this project is not available. Ask your administrator to check it.';
    if (p.GitHub_Enabled__c && p.GitHub_Connection_Status__c != 'Connected')
      return 'This project is not connected to GitHub. Ask your administrator to test the connection.';
    if (AIUsageBudget.spent(month))
      return AIUsageBudget.SPENT;
    return null;
  }
  private static String notice(AIUsageBudget.Usage month) {
    return month == null ||
      month.percent() < AIUsageBudget.WARN_PERCENT ||
      AIUsageBudget.spent(month)
      ? null
      : 'This project has used ' +
        month.percent() +
        '% of its token budget for this month. New builds stop when it is used up.';
  }
  public static Map<String, Object> home() {
    List<AI_Project__c> projects = [
      SELECT
        Id,
        Name,
        Build_Workflow_Key__c,
        GitHub_Enabled__c,
        GitHub_Connection_Status__c
      FROM AI_Project__c
      WHERE Build_Workflow_Key__c != NULL
      WITH USER_MODE
      ORDER BY Name
      LIMIT 50
    ];
    Map<String, Id> workflows = published(projects);
    Map<Id, AIUsageBudget.Usage> budgets = AIUsageBudget.read(
      new Map<Id, AI_Project__c>(projects).keySet()
    );
    List<Object> choices = new List<Object>();
    Set<String> keys = new Set<String>();
    for (AI_Project__c p : projects) {
      keys.add(p.Build_Workflow_Key__c);
      choices.add(
        new Map<String, Object>{
          'id' => p.Id,
          'name' => p.Name,
          'problem' => problem(p, workflows, budgets.get(p.Id)),
          'notice' => notice(budgets.get(p.Id))
        }
      );
    }
    List<Object> builds = new List<Object>();
    Set<Id> seen = new Set<Id>();
    for (AI_Run__c r : [
      SELECT Id, Status__c, CreatedDate, Requirement__c, Requirement__r.Name
      FROM AI_Run__c
      WHERE
        CreatedById = :UserInfo.getUserId()
        AND Workflow__r.Workflow_Key__c IN :keys
        AND Requirement__r.Project__c IN :projects
        AND Status__c != NULL
      WITH USER_MODE
      ORDER BY CreatedDate DESC, Id DESC
      LIMIT 100
    ]) {
      // Only the latest attempt of each request is shown.
      if (!seen.add(r.Requirement__c))
        continue;
      builds.add(
        new Map<String, Object>{
          'runId' => r.Id,
          'name' => r.Requirement__r.Name,
          'state' => state(r.Status__c),
          'created' => r.CreatedDate
        }
      );
      if (builds.size() == 10)
        break;
    }
    return new Map<String, Object>{ 'projects' => choices, 'builds' => builds };
  }

  @TestVisible
  private static String title(String request) {
    String line = request.trim().split('\\r?\\n')[0].normalizeSpace();
    return line.abbreviate(80);
  }
  public static Id start(Id projectId, String request, String details) {
    if (String.isBlank(request))
      throw new BuildException('Describe what you want to build.');
    List<AI_Project__c> projects = [
      SELECT
        Id,
        Build_Workflow_Key__c,
        GitHub_Enabled__c,
        GitHub_Connection_Status__c
      FROM AI_Project__c
      WHERE Id = :projectId AND Build_Workflow_Key__c != NULL
      WITH USER_MODE
    ];
    if (projects.isEmpty())
      throw new BuildException('Choose an available project.');
    Map<String, Id> workflows = published(projects);
    String issue = problem(
      projects[0],
      workflows,
      AIUsageBudget.read(projectId)
    );
    if (issue != null)
      throw new BuildException(issue);
    Map<String, Object> saved = AIRequirementService.saveDraft(
      new AI_Requirement__c(
        Name = title(request),
        Description__c = request.trim(),
        Acceptance_Criteria__c = String.isBlank(details)
          ? null
          : details.trim(),
        Project__c = projectId,
        Workflow__c = workflows.get(
          projects[0].Build_Workflow_Key__c.toLowerCase()
        )
      ),
      null
    );
    return AIRequirementService.launch(
        ((AI_Requirement__c) saved.get('record')).Id,
        (String) saved.get('revision'),
        null
      )
      .get('runId');
  }
  public static Id retry(Id runId) {
    Id requirement = [
      SELECT Requirement__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
    ]
    .Requirement__c;
    return AIRequirementService.launch(
        requirement,
        (String) AIRequirementService.detail(requirement).get('revision'),
        runId
      )
      .get('runId');
  }

  // Runs only the step that failed again. Finished and approved steps stay.
  public static void resume(Id runId) {
    try {
      AIRunService.resume(runId);
    } catch (AIChangeSet.InvalidException e) {
      throw new BuildException(
        e.getMessage() == AIUsageBudget.CODE
          ? AIUsageBudget.SPENT
          : 'This build cannot continue any more. Start it again instead.'
      );
    }
  }

  private static String state(String status) {
    switch on status {
      when 'Waiting for Approval' {
        return 'approval';
      }
      when 'Completed' {
        return 'done';
      }
      when 'Failed' {
        return 'stopped';
      }
      when 'Rejected' {
        return 'rejected';
      }
      when 'Cancelled' {
        return 'cancelled';
      }
      when else {
        return 'working';
      }
    }
  }
  // The usual route through the saved workflow, without failure branches.
  @TestVisible
  private static List<AIWorkflowDefinition.Node> route(AIWorkflowDefinition d) {
    List<AIWorkflowDefinition.Node> path = new List<AIWorkflowDefinition.Node>();
    Set<String> visited = new Set<String>();
    AIWorkflowDefinition.Node n = d.getNode(d.startNode);
    while (n != null && visited.add(n.id)) {
      if (n.type != 'start' && n.type != 'end')
        path.add(n);
      String next = n.transitions.get('success') ??
        n.transitions.get('approved') ?? n.transitions.get('true');
      if (next == null && !n.transitions.isEmpty())
        next = n.transitions.values()[0];
      n = next == null ? null : d.getNode(next);
    }
    return path;
  }
  private static String phase(
    AIWorkflowDefinition.Node n,
    Map<String, AI_Agent__c> agents,
    String previous
  ) {
    switch on n.type {
      when 'agent' {
        return ROLE_PHASES.get(agents.get(n.agentKey)?.Agent_Role__c) ??
          (n.label ?? 'Work').left(40);
      }
      when 'approval' {
        return previous ?? 'Review';
      }
      when 'publishChanges', 'createPullRequest' {
        return 'Publish';
      }
      when 'runAutomatedTests' {
        return n.config?.get('inspect') == true ? 'Check' : 'Test';
      }
      when else {
        return previous ?? 'Prepare';
      }
    }
  }

  public static Map<String, Object> progress(Id runId) {
    Map<String, Object> detail = AIRunMonitoringService.detail(runId, false);
    AI_Run__c r = (AI_Run__c) detail.get('run');
    AI_Run__c snap = [
      SELECT
        Workflow_Snapshot__c,
        Agent_Config_Snapshot__c,
        Requirement__r.Description__c,
        Requirement__r.Acceptance_Criteria__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
    ];
    AIWorkflowDefinition plan = AIWorkflowParser.parse(
      snap.Workflow_Snapshot__c
    );
    Map<String, AI_Agent__c> agents = snap.Agent_Config_Snapshot__c == null
      ? new Map<String, AI_Agent__c>()
      : (Map<String, AI_Agent__c>) JSON.deserialize(
          AIExecutionContext.restore(snap.Agent_Config_Snapshot__c),
          Map<String, AI_Agent__c>.class
        );

    // Attempts arrive newest first.
    Map<String, AI_Step_Run__c> latest = new Map<String, AI_Step_Run__c>();
    for (AI_Step_Run__c s : (List<AI_Step_Run__c>) detail.get('attempts'))
      if (!latest.containsKey(s.Node_Key__c))
        latest.put(s.Node_Key__c, s);

    List<AIWorkflowDefinition.Node> path = route(plan);
    Integer current = position(path, r.Current_Node_Key__c, latest);
    String state = state(r.Status__c);
    List<Map<String, Object>> steps = new List<Map<String, Object>>();
    List<Object> results = new List<Object>();
    String previous, active;
    for (Integer i = 0; i < path.size(); i++) {
      AIWorkflowDefinition.Node n = path[i];
      String label = phase(n, agents, previous);
      if (label != previous)
        steps.add(
          new Map<String, Object>{
            'key' => n.id,
            'label' => label,
            'state' => 'todo'
          }
        );
      previous = label;
      Map<String, Object> step = steps[steps.size() - 1];
      if (i == current)
        active = label;
      if (state == 'done' || i < current) {
        if (step.get('state') == 'todo')
          step.put('state', 'done');
      } else if (i == current)
        step.put('state', state);
      AI_Step_Run__c s = latest.get(n.id);
      // A later step may still show an attempt from before a revision.
      if (
        n.type == 'agent' &&
        s?.Status__c == 'Completed' &&
        (state == 'done' ||
        i <= current)
      )
        results.add(
          new Map<String, Object>{
            'stepId' => s.Id,
            'title' => RESULT_TITLES.containsKey(label)
              ? RESULT_TITLES.get(label)
              : label
          }
        );
    }

    Map<String, Object> result = new Map<String, Object>{
      'runId' => runId,
      'number' => r.Name,
      'name' => r.Requirement__r.Name,
      'request' => snap.Requirement__r.Description__c,
      'details' => snap.Requirement__r.Acceptance_Criteria__c,
      'state' => state,
      'phase' => active,
      'started' => r.Started_At__c,
      'canCancel' => detail.get('canCancel') == true,
      'steps' => steps,
      'results' => results,
      'pull' => detail.get('publication'),
      'checks' => checks(path, latest)
    };
    if (state == 'approval')
      for (AI_Step_Run__c s : latest.values())
        if (
          s.Node_Type__c == 'approval' &&
          s.Status__c == 'Waiting for Approval'
        )
          result.put('approvalStep', s.Id);
    if (state == 'stopped') {
      AI_Step_Run__c failed;
      for (AI_Step_Run__c s : latest.values())
        if (
          s.Status__c == 'Failed' &&
          (failed == null ||
          s.Sequence__c > failed.Sequence__c)
        )
          failed = s;
      List<String> blocked = failed?.Error_Code__c == 'PROPOSAL_UNAVAILABLE'
        ? blocker(
            [
              SELECT Tool_Trace__c
              FROM AI_Step_Run__c
              WHERE Id = :failed.Id
              WITH USER_MODE
            ]
            .Tool_Trace__c
          )
        : null;
      List<String> why = blocked ??
        explain(failed?.Error_Code__c, r.Error_Details__c, active);
      if (failed?.Error_Code__c == 'CI_GATE_FAILED')
        result.put('problems', problems(runId, failed.Id));
      Boolean further = blocked == null && AIRunContinuation.available(runId);
      result.put('canContinue', further);
      result.put('unclear', blocked != null);
      result.put('reason', why[0]);
      result.put(
        'advice',
        further
          ? (why.size() > 2 ? why[2] + ' ' : '') +
            'Select Continue to do only this step again. Finished and approved steps stay.'
          : why[1]
      );
    }
    return result;
  }
  // Filtered messages from the failed check, when the workflow collects them.
  @TestVisible
  private static List<String> problems(Id runId, Id stepId) {
    List<String> result = new List<String>();
    String report = AICiGate.view(runId, stepId, false);
    if (report != null)
      for (
        AICiApi.Finding f : ((AICiGate.Report) JSON.deserialize(
            report,
            AICiGate.Report.class
          ))
          .errors ?? new List<AICiApi.Finding>()
      )
        result.add(f.message);
    return result;
  }
  // Reasons that would stop the same request again at the same place.
  @TestVisible
  private static List<String> blocker(String trace) {
    trace = trace ?? '';
    if (trace.contains('Required implementation details appear missing'))
      return new List<String>{
        'Your request is missing a detail the Developer agent needs.',
        'Open "What we understood" below and look at the open questions. Then select "Edit the request" and add the answers.'
      };
    if (trace.contains('An existing source file or its original SHA'))
      return new List<String>{
        'This build needs a file the Developer agent could not read in full.',
        'Select "Edit the request" and ask for a change to the component only, not to a page.'
      };
    return null;
  }
  private static Integer position(
    List<AIWorkflowDefinition.Node> path,
    String currentKey,
    Map<String, AI_Step_Run__c> latest
  ) {
    Integer found = 0;
    Decimal highest = -1;
    for (Integer i = 0; i < path.size(); i++) {
      if (path[i].id == currentKey)
        return i;
      Decimal seq = latest.get(path[i].id)?.Sequence__c;
      if (seq != null && seq > highest) {
        highest = seq;
        found = i;
      }
    }
    return found;
  }
  // Never report success for checks that did not run.
  private static String checks(
    List<AIWorkflowDefinition.Node> path,
    Map<String, AI_Step_Run__c> latest
  ) {
    String result = 'none';
    for (AIWorkflowDefinition.Node n : path)
      if (n.type == 'runAutomatedTests' && !AIPrecheck.enabled(n)) {
        AI_Step_Run__c s = latest.get(n.id);
        if (s == null)
          return 'pending';
        if (s.Status__c == 'Failed')
          return 'failed';
        if (s.Status__c != 'Completed' || s.Outcome__c != 'success')
          return 'pending';
        result = 'passed';
      }
    return result;
  }
  // Returns the reason, what to do in a new build, and what to do before the
  // build can continue, if anything.
  @TestVisible
  private static List<String> explain(
    String code,
    String detail,
    String phase
  ) {
    code = code ?? '';
    detail = detail ?? '';
    if (code == 'CI_GATE_FAILED')
      return new List<String>{
        'The automatic checks found a problem.',
        'Do not merge the pull request. Open it to see which check failed, then start again and mention that problem in your request.'
      };
    if (code == 'CI_TIMEOUT')
      return new List<String>{
        'The automatic checks took too long.',
        'Open the pull request to see whether they finished before you merge anything.'
      };
    if (code.startsWith('CI_'))
      return new List<String>{
        'The automatic checks could not be confirmed.',
        'Look at the checks on GitHub before you merge anything, or ask your administrator.'
      };
    if (code == 'FORBIDDEN' || code == 'UNAUTHORIZED')
      return new List<String>{
        'A connected service refused access.',
        'Ask your administrator to check the connection.',
        'Ask your administrator to check the connection first.'
      };
    if (AIRetryService.transientCode(code)) {
      String service = phase == 'Publish' ||
        phase == 'Test'
        ? 'GitHub'
        : 'OpenAI';
      return new List<String>{
        code == 'HTTP_429'
          ? service +
            ' did not accept more requests, also after waiting. The limit of the account may be reached.'
          : service + ' was not available, also after several attempts.',
        'Wait a few minutes, then try again.',
        'Wait a few minutes.'
      };
    }
    if (code == 'MODEL_INCOMPLETE')
      return new List<String>{
        'The answer of an agent was cut off because it was too long.',
        'Try again. If it stops again, ask for a smaller change.'
      };
    if (code == 'DEADLINE' || detail == 'DEADLINE')
      return new List<String>{
        'The build reached its time limit of two hours.',
        'Try again.'
      };
    if (code == AIUsageBudget.CODE || detail == AIUsageBudget.SPENT)
      return new List<String>{
        'This project has used its token budget for this month.',
        'Ask your administrator to raise it, or wait until next month.',
        'Ask your administrator to raise it, or wait until next month.'
      };
    if (
      detail.containsIgnoreCase('token budget') ||
      detail.contains('CONTEXT_BUDGET') ||
      detail == AIContextBudget.REQUIRED
    )
      return new List<String>{
        'This build reached its usage limit.',
        'Ask for a smaller change.'
      };
    if (
      AIChangeSet.guidance.containsKey(code) ||
      AIChangeSet.guidance.values().contains(detail) ||
      detail.contains('PROPOSAL_UNAVAILABLE')
    )
      return new List<String>{
        'The Developer agent could not produce a usable change.',
        'Try again. If it stops again, ask for one small change and name the component.'
      };
    if (
      code == 'EXTERNAL_OUTCOME_UNKNOWN' ||
      code == 'TRANSPORT_UNCERTAIN' ||
      detail == 'EXTERNAL_OUTCOME_UNKNOWN'
    )
      return new List<String>{
        'The answer to the last request got lost.',
        'Check GitHub for an open pull request before you try again.'
      };
    if (AIPublicationGate.guidance.containsKey(code))
      return new List<String>{
        'The approved changes could not be published.',
        'Start again, so the work uses the latest code.'
      };
    return new List<String>{
      'Something went wrong during the ' +
      (phase ?? 'first') +
      ' step.',
      'Try again. If it stops again, open the technical details.'
    };
  }

  public static String result(Id runId, Id stepId) {
    AI_Step_Run__c step = [
      SELECT Id
      FROM AI_Step_Run__c
      WHERE
        Id = :stepId
        AND Run__c = :runId
        AND Node_Type__c = 'agent'
        AND Status__c = 'Completed'
      WITH USER_MODE
    ];
    Map<String, Object> data = AIRunMonitoringService.inspect(runId, step.Id);
    ContentVersion file = (ContentVersion) data.get('outputFile');
    if (file == null)
      return (String) data.get('output');
    String text = [
        SELECT VersionData
        FROM ContentVersion
        WHERE Id = :file.Id
        WITH USER_MODE
      ]
      .VersionData.toString();
    return AIApprovalService.sensitive(text) ? null : text;
  }
}
