@IsTest
private class AIProjectGitHubTest {
  @TestSetup
  static void setup() {
    insert new AI_Project__c(
      Name = 'Project',
      GitHub_Enabled__c = true,
      GitHub_Owner__c = 'org',
      GitHub_Repository__c = 'demo'
    );
  }
  private static Id project() {
    return [SELECT Id FROM AI_Project__c LIMIT 1].Id;
  }
  private static String version(Id key) {
    return (String) AIProjectGitHubController.load(key).get('version');
  }
  private class Mock implements HttpCalloutMock {
    Integer status;
    String branch;
    Id changeId;
    Mock(Integer status, String branch) {
      this.status = status;
      this.branch = branch;
    }
    public HttpResponse respond(HttpRequest req) {
      String base = 'callout:AgentOps_GitHub/repos/org/demo';
      HttpResponse res = new HttpResponse();
      Boolean repository = req.getEndpoint() == base;
      if (repository) {
        res.setStatusCode(branch == null ? status : 200);
        res.setBody('{"full_name":"org/demo","default_branch":"develop"}');
      } else if (req.getEndpoint().contains('?')) {
        res.setStatusCode(200);
        res.setBody('[{"name":"feature/x","commit":{"sha":"123"}}]');
      } else {
        Assert.areEqual(base + '/branches/' + branch, req.getEndpoint());
        res.setStatusCode(status);
        res.setBody(
          JSON.serialize(
            new Map<String, Object>{
              'name' => branch.replace('%2F', '/'),
              'commit' => new Map<String, String>{ 'sha' => '123' }
            }
          )
        );
        if (changeId != null)
          update new AI_Project__c(
            Id = changeId,
            GitHub_Repository__c = 'changed'
          );
      }
      return res;
    }
  }
  private static Map<String, Object> verify(
    Id key,
    Integer status,
    String branch
  ) {
    Test.setMock(HttpCalloutMock.class, new Mock(status, branch));
    return AIProjectGitHubController.verify(key, version(key));
  }
  private static void unresolved(Id key) {
    try {
      AIProjectGitHubService.resolve(key);
      Assert.fail();
    } catch (AIProjectGitHubService.InvalidRequestException expected) {
    }
  }
  @IsTest
  static void optional() {
    AI_Project__c p = new AI_Project__c(Name = 'Offline');
    insert p;
    Id key = p.Id;
    Assert.areEqual(
      'Not Configured',
      AIProjectGitHubController.load(key).get('status')
    );
    unresolved(key);
    try {
      AIProjectGitHubController.verify(key, version(key));
      Assert.fail();
    } catch (AuraHandledException expected) {
    }
    try {
      AIProjectGitHubController.branches(key, version(key));
      Assert.fail();
    } catch (AuraHandledException expected) {
    }
    Assert.areEqual(0, Limits.getCallouts());
    Map<String, Object> result = AIProjectGitHubController.save(
      key,
      version(key),
      true,
      'org',
      'demo',
      'feature/x'
    );
    Assert.areEqual('Not Verified', result.get('status'));
    Assert.areEqual('https://github.com/org/demo', result.get('url'));
    unresolved(key);
    update new AI_Project__c(Id = key, Name = 'Renamed');
    Assert.areEqual(
      'Renamed',
      [SELECT Name FROM AI_Project__c WHERE Id = :key].Name
    );
  }
  @IsTest
  static void invalid() {
    Id key = project();
    for (
      List<String> row : new List<List<String>>{
        new List<String>{ null, 'demo', null },
        new List<String>{ 'org', null, null },
        new List<String>{ 'https://host', 'demo', null },
        new List<String>{ 'org', '../x', null },
        new List<String>{ 'org', 'demo', 'bad..branch' },
        new List<String>{ 'org', 'demo', 'ref:bad' }
      }
    ) {
      try {
        AIProjectGitHubController.save(
          key,
          version(key),
          true,
          row[0],
          row[1],
          row[2]
        );
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
    }
    Assert.isFalse(
      Database.update(
          new AI_Project__c(Id = key, GitHub_Repository__c = 'bad/name'),
          false
        )
        .isSuccess()
    );
  }
  @IsTest
  static void fallback() {
    Test.startTest();
    Id key = project();
    Map<String, Object> result = verify(key, 200, 'develop');
    Test.stopTest();
    Assert.areEqual(
      'Connected',
      result.get('status'),
      String.valueOf(result.get('error')) ?? 'Unexpected response'
    );
    Assert.areEqual('develop', result.get('defaultBranch'));
    Assert.isNotNull(result.get('checked'));
    Assert.areEqual('develop', AIProjectGitHubService.resolve(key).branch);
    update new AI_Project__c(
      Id = key,
      GitHub_Default_Branch__c = 'spoof',
      GitHub_Connection_Status__c = 'Failed'
    );
    Assert.areEqual('develop', AIProjectGitHubService.resolve(key).branch);
    update new AI_Project__c(Id = key, GitHub_Target_Branch__c = 'feature/x');
    result = AIProjectGitHubController.load(key);
    Assert.areEqual('Not Verified', result.get('status'));
    Assert.isNull(result.get('checked'));
    Assert.isNull(result.get('defaultBranch'));
    unresolved(key);
  }
  @IsTest
  static void target() {
    Id key = project();
    update new AI_Project__c(Id = key, GitHub_Target_Branch__c = 'feature/x');
    Test.startTest();
    Map<String, Object> result = verify(key, 200, 'feature%2Fx');
    Test.stopTest();
    Assert.areEqual('feature/x', result.get('target'));
    Assert.areEqual('develop', result.get('defaultBranch'));
    Assert.areEqual('feature/x', AIProjectGitHubService.resolve(key).branch);
    update new AI_Project__c(Id = key, GitHub_Enabled__c = false);
    unresolved(key);
    Assert.areEqual(
      'Not Configured',
      AIProjectGitHubController.load(key).get('status')
    );
  }
  @IsTest
  static void listing() {
    Test.startTest();
    Id key = project();
    Test.setMock(HttpCalloutMock.class, new Mock(200, null));
    Map<String, Object> result = AIProjectGitHubController.branches(
      key,
      version(key)
    );
    Assert.areEqual(
      new List<String>{ 'feature/x' },
      result.get('names'),
      String.valueOf(result.get('error')) ?? 'Unexpected response'
    );
    Test.stopTest();
  }
  @IsTest
  static void failure0() {
    failed(401, 'UNAUTHORIZED', null);
  }
  @IsTest
  static void failure1() {
    failed(403, 'FORBIDDEN', null);
  }
  @IsTest
  static void failure2() {
    failed(404, 'NOT_FOUND_OR_HIDDEN', null);
  }
  @IsTest
  static void failure3() {
    failed(429, 'RATE_LIMITED', null);
  }
  @IsTest
  static void failure4() {
    failed(404, 'Target branch', 'develop');
  }

  private static void failed(Integer status, String message, String branch) {
    Id key = project();
    Test.startTest();
    Map<String, Object> result = verify(key, status, branch);
    Test.stopTest();
    Assert.areEqual('Failed', result.get('status'));
    Assert.isTrue(
      ((String) result.get('error')).contains(message),
      String.valueOf(result.get('error')) ?? 'Unexpected response'
    );
    Assert.isNotNull(result.get('checked'));
    unresolved(key);
  }
  @IsTest
  static void stale() {
    Test.startTest();
    Id key = project();
    String prior = version(key);
    Mock mock = new Mock(200, 'develop');
    mock.changeId = key;
    Test.setMock(HttpCalloutMock.class, mock);
    try {
      AIProjectGitHubController.verify(key, prior);
      Assert.fail();
    } catch (AuraHandledException expected) {
      Assert.isTrue(
        expected.getMessage().contains('changed'),
        expected.getMessage()
      );
    }
    Map<String, Object> result = AIProjectGitHubController.load(key);
    Test.stopTest();
    Assert.areEqual('changed', result.get('repo'));
    Assert.isNull(result.get('checked'));
    try {
      AIProjectGitHubController.save(key, prior, true, 'org', 'demo', '');
      Assert.fail();
    } catch (AuraHandledException expected) {
    }
  }
  @IsTest
  static void denied() {
    Id key = project();
    String username = 'p' + System.now().getTime() + '@example.invalid';
    User limited = new User(
      Username = username,
      Alias = 'limited',
      Email = username,
      LastName = 'Restricted',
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
    insert limited;
    System.runAs(limited) {
      try {
        AIProjectGitHubController.load(key);
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
      try {
        AIProjectGitHubController.verify(key, 'invalid');
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
      Assert.areEqual(0, Limits.getCallouts());
    }
    insert as system new PermissionSetAssignment(
      AssigneeId = limited.Id,
      PermissionSetId = [
        SELECT Id
        FROM PermissionSet
        WHERE Name = 'AgentOps_Access'
        LIMIT 1
      ]
      .Id
    );
    System.runAs(limited) {
      Assert.isTrue(AI_Project__c.GitHub_Owner__c.getDescribe().isUpdateable());
      Assert.isFalse(
        AI_Project__c.GitHub_Connection_Status__c.getDescribe().isUpdateable()
      );
      try {
        AIProjectGitHubController.load(key);
        Assert.fail();
      } catch (AuraHandledException expected) {
      }
      AI_Project__c mine = new AI_Project__c(Name = 'Mine');
      insert as user mine;
      Assert.areEqual(
        true,
        AIProjectGitHubController.load(mine.Id).get('canEdit')
      );
      AIProjectGitHubController.save(
        mine.Id,
        version(mine.Id),
        true,
        'org',
        'demo',
        null
      );
      Test.startTest();
      Assert.areEqual(
        'Connected',
        verify(mine.Id, 200, 'develop').get('status')
      );
      Test.stopTest();
    }
  }
}
