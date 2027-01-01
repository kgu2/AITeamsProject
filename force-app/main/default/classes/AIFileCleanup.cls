// Removes old working Files of finished runs. Approval evidence always stays.
//   preview: new AIFileCleanup().candidates(...)   run: Database.executeBatch(new AIFileCleanup(), 1)
// A removed File stays in the Recycle Bin for 15 days.
public with sharing class AIFileCleanup implements Database.Batchable<SObject>, Schedulable {
  public static final Integer KEEP_DAYS = 90;
  private static final Set<String> STOPPED = new Set<String>{
    'Failed',
    'Cancelled'
  };
  // Compared by the first 15 characters. Part of a hash can look like an ID, so
  // a match is never converted to one. A false match only keeps more.
  private static final Pattern FILE_ID = Pattern.compile(
    '06[89][a-zA-Z0-9]{12}'
  );
  private final Integer keepDays;
  public AIFileCleanup() {
    this(KEEP_DAYS);
  }
  public AIFileCleanup(Integer keepDays) {
    if (keepDays == null || keepDays < 30)
      throw new AIExecutionContext.ExecutionException(
        'Keep Files for at least 30 days.'
      );
    this.keepDays = keepDays;
  }
  public void execute(SchedulableContext ctx) {
    // One run at a time, because its saved state can be large.
    Database.executeBatch(new AIFileCleanup(keepDays), 1);
  }
  public Database.QueryLocator start(Database.BatchableContext ctx) {
    Datetime before = System.now().addDays(-keepDays);
    return Database.getQueryLocator(
      [
        SELECT Id
        FROM AI_Run__c
        WHERE
          Status__c IN ('Completed', 'Failed', 'Cancelled', 'Rejected')
          AND Completed_At__c < :before
        WITH USER_MODE
      ]
    );
  }
  public void execute(Database.BatchableContext ctx, List<SObject> scope) {
    for (SObject run : scope)
      delete as user candidates(run.Id);
  }
  public void finish(Database.BatchableContext ctx) {
  }

  @TestVisible
  private static void collect(Set<String> found, String source) {
    if (source == null)
      return;
    // Read in overlapping parts, because Apex limits the work of one matcher.
    for (Integer i = 0; i < source.length(); i += 8192) {
      Matcher ids = FILE_ID.matcher(
        source.substring(i, Math.min(i + 8210, source.length()))
      );
      while (ids.find())
        found.add(ids.group());
    }
  }
  // A stopped run that never reached a publication approval keeps only what an
  // approval shows. Every other run loses only superseded copies of its state.
  public static List<ContentDocument> candidates(Id runId) {
    AI_Run__c run = [
      SELECT Status__c, Context_JSON__c, Agent_Config_Snapshot__c
      FROM AI_Run__c
      WHERE Id = :runId
      WITH USER_MODE
    ];
    Set<String> needed = new Set<String>();
    Boolean publication = false;
    // Approval links are internal. They only widen what is kept.
    for (AI_Approval__c a : [
      SELECT Context_JSON__c, Git_State__c
      FROM AI_Approval__c
      WHERE Run__c = :runId
      WITH SYSTEM_MODE
    ]) {
      collect(needed, a.Context_JSON__c);
      collect(needed, a.Git_State__c);
      publication = publication || a.Git_State__c != null;
    }
    Boolean thorough = STOPPED.contains(run.Status__c) && !publication;
    if (!thorough) {
      collect(needed, run.Context_JSON__c);
      collect(needed, run.Agent_Config_Snapshot__c);
      for (AI_Step_Run__c s : [
        SELECT Input__c, Output__c
        FROM AI_Step_Run__c
        WHERE Run__c = :runId
        WITH USER_MODE
      ]) {
        collect(needed, s.Input__c);
        collect(needed, s.Output__c);
      }
    }
    List<ContentDocument> result = new List<ContentDocument>();
    Set<Id> kept = new Set<Id>(), seen = new Set<Id>();
    List<ContentVersion> files = [
      SELECT Id, ContentDocumentId, Title
      FROM ContentVersion
      WHERE FirstPublishLocationId = :runId
      WITH USER_MODE
    ];
    for (ContentVersion v : files)
      if (
        needed.contains(String.valueOf(v.Id).left(15)) ||
        needed.contains(String.valueOf(v.ContentDocumentId).left(15)) ||
        (!thorough && v.Title != AIExecutionContext.STATE_TITLE)
      )
        kept.add(v.ContentDocumentId);
    for (ContentVersion v : files)
      if (!kept.contains(v.ContentDocumentId) && seen.add(v.ContentDocumentId))
        result.add(new ContentDocument(Id = v.ContentDocumentId));
    return result;
  }
}
