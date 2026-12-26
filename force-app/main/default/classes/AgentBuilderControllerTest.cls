@IsTest
private class AgentBuilderControllerTest {
  private static AI_Agent__c sample(String name, String key) {
    return new AI_Agent__c(
      Name = name,
      Agent_Key__c = key,
      System_Prompt__c = 'Private'
    );
  }
  @IsTest
  static void searchAndPage() {
    insert new List<AI_Agent__c>{
      sample('Beta', 'b'),
      sample('Alpha', 'a'),
      sample('Alpha', 'aa')
    };
    List<AI_Agent__c> rows = AgentBuilderController.listAgents(
      null,
      null,
      null
    );
    Assert.areEqual(3, rows.size());
    Assert.areEqual('Alpha', rows[0].Name);
    Assert.areEqual('Beta', rows[2].Name);
    Assert.isFalse(
      rows[0].getPopulatedFieldsAsMap().containsKey('System_Prompt__c')
    );
    Assert.areEqual(
      rows[1].Id,
      AgentBuilderController.listAgents('alp', rows[0].Name, rows[0].Id)[0].Id
    );
    Assert.areEqual(
      1,
      AgentBuilderController.listAgents('eta', null, null).size()
    );
    Assert.areEqual(
      0,
      AgentBuilderController.listAgents('%', null, null).size()
    );
  }
  @IsTest
  static void privateAgents() {
    insert sample('Private', 'private');
    User reader = new User(
      Alias = 'agreader',
      LastName = 'Reader',
      Email = 'reader@example.invalid',
      Username = 'reader.' +
        UserInfo.getOrganizationId() +
        '.' +
        Datetime.now().getTime() +
        '@example.invalid',
      ProfileId = [
        SELECT Id
        FROM Profile
        WHERE Name = 'Minimum Access - Salesforce'
        LIMIT 1
      ]
      .Id,
      TimeZoneSidKey = 'America/New_York',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert reader;
    }
    System.runAs(reader) {
      try {
        AgentBuilderController.listAgents('', null, null);
        Assert.fail('Read should be denied');
      } catch (AuraHandledException ex) {
        Assert.isNotNull(ex);
      }
    }
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert new PermissionSetAssignment(
        AssigneeId = reader.Id,
        PermissionSetId = [
          SELECT Id
          FROM PermissionSet
          WHERE Name = 'AgentOps_Access'
        ]
        .Id
      );
    }
    System.runAs(reader) {
      Assert.isTrue(
        AgentBuilderController.listAgents('', null, null).isEmpty()
      );
      AI_Agent__c own = sample('Mine', 'mine');
      insert as user own;
      own.Description__c = 'Edited';
      update as user own;
      Assert.areEqual(
        own.Id,
        AgentBuilderController.listAgents('', null, null)[0].Id
      );
    }
  }
}
