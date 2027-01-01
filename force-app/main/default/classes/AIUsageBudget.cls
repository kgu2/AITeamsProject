// Monthly model token limit of a project. A blank limit changes nothing.
public with sharing class AIUsageBudget {
  public static final String CODE = 'MONTHLY_BUDGET';
  public static final String SPENT = 'This project has used its token budget for this month. Ask your administrator to raise it, or wait until next month.';
  public static final Integer WARN_PERCENT = 80;
  // Tokens this job has used but not saved yet.
  public static Integer unsaved = 0;
  public class Usage {
    public Long allowed, used;
    public Long remaining() {
      return Math.max(0, allowed - used);
    }
    public Integer percent() {
      return allowed <= 0
        ? 100
        : Integer.valueOf(Math.min(100, (used * 100) / allowed));
    }
  }
  // A user may not see every run of the project, but all of them count.
  // Only the two totals leave this class.
  private without sharing class Ledger {
    private Map<Id, Usage> read(Set<Id> projects, Datetime since) {
      Map<Id, Usage> result = new Map<Id, Usage>();
      for (AI_Project__c p : [
        SELECT Monthly_Token_Budget__c
        FROM AI_Project__c
        WHERE Id IN :projects AND Monthly_Token_Budget__c != NULL
        WITH SYSTEM_MODE
      ]) {
        Usage u = new Usage();
        u.allowed = p.Monthly_Token_Budget__c.longValue();
        u.used = 0;
        result.put(p.Id, u);
      }
      if (result.isEmpty())
        return result;
      for (AggregateResult row : [
        SELECT Requirement__r.Project__c project, SUM(Total_Tokens__c) tokens
        FROM AI_Run__c
        WHERE
          Requirement__r.Project__c IN :result.keySet()
          AND Started_At__c >= :since
        WITH SYSTEM_MODE
        GROUP BY Requirement__r.Project__c
      ])
        result.get((Id) row.get('project')).used = ((Decimal) row.get(
            'tokens'
          ) ?? 0)
          .longValue();
      return result;
    }
  }
  // Projects without a limit are left out.
  public static Map<Id, Usage> read(Set<Id> projects) {
    Datetime now = System.now();
    return new Ledger()
      .read(
        projects,
        Datetime.newInstanceGmt(now.yearGmt(), now.monthGmt(), 1)
      );
  }
  public static Usage read(Id projectId) {
    return projectId == null
      ? null
      : read(new Set<Id>{ projectId }).get(projectId);
  }
  public static Boolean spent(Usage month) {
    return month != null && month.remaining() <= 0;
  }
  // What the next request may use. Checked again before every model request,
  // because other runs of the same project use the same budget.
  public static Integer available(AIExecutionContext c) {
    Integer own = c.maxTokens - c.totalTokens;
    Usage month = read(c.requirement?.Project__c);
    return month == null
      ? own
      : Integer.valueOf(Math.min((Long) own, month.remaining() - unsaved));
  }
  public static Boolean limits(AIExecutionContext c, Integer available) {
    return available < c.maxTokens - c.totalTokens;
  }
}
