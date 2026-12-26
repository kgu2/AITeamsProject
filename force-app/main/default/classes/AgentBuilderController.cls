public with sharing class AgentBuilderController {
  // Page size 50 plus one row to signal another page.
  @AuraEnabled(cacheable=true)
  public static List<AI_Agent__c> listAgents(
    String search,
    String afterName,
    Id afterId
  ) {
    String term = String.isBlank(search) ? '' : search.trim().left(80);
    String pattern =
      '%' +
      term.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_') +
      '%';
    try {
      if (afterId == null) {
        return [
          SELECT Id, Name, Agent_Role__c, Is_Active__c
          FROM AI_Agent__c
          WHERE Name LIKE :pattern
          WITH USER_MODE
          ORDER BY Name, Id
          LIMIT 51
        ];
      }
      return [
        SELECT Id, Name, Agent_Role__c, Is_Active__c
        FROM AI_Agent__c
        WHERE
          Name LIKE :pattern
          AND (Name > :afterName
          OR (Name = :afterName
          AND Id > :afterId))
        WITH USER_MODE
        ORDER BY Name, Id
        LIMIT 51
      ];
    } catch (QueryException ex) {
      throw new AuraHandledException(
        'Unable to read agents. Check your agent and field permissions.'
      );
    }
  }
}
