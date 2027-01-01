@IsTest
private class AIChangeSetTest {
  static String proposal(String files) {
    return '{"schemaVersion":"1","changeSetId":"test","summary":"Summary","tests":"check","limitations":"none","commitMessage":"Test","files":[' +
      files +
      ']}';
  }
  static String file(String path, String content) {
    return JSON.serialize(
      new Map<String, String>{
        'operation' => 'CREATE',
        'path' => path,
        'content' => content
      }
    );
  }
  static void invalid(String raw) {
    Boolean failed = false;
    try {
      AIChangeSet.parse(raw);
    } catch (Exception expected) {
      failed = true;
    }
    Assert.isTrue(failed, raw.left(150));
  }
  @IsTest
  static void emptyProposal() {
    for (String value : new List<String>{ '[]', 'null' }) {
      String raw = proposal('').replace('[]', value);
      try {
        AIChangeSet.parse(raw);
        Assert.fail('No proposal can be approved');
      } catch (AIChangeSet.InvalidException e) {
        Assert.areEqual(
          value == '[]' ? 'INVALID_FILE_COUNT' : 'PROPOSAL_UNAVAILABLE',
          e.getMessage()
        );
        String guidanceText = AIChangeSet.guidance.get(e.getMessage());
        Assert.areEqual(
          guidanceText,
          AIRunMonitoringService.failure(guidanceText)
        );
      }
    }
    for (
      String known : new List<String>{
        'Correction requires human investigation.',
        'Insufficient workflow token budget. Remaining: 5, estimated input with overhead: 900, minimum output: 16. No request sent.',
        'Workflow token budget exceeded. Provider reported 90 tokens with 10 remaining.'
      }
    )
      Assert.areEqual(known, AIRunMonitoringService.failure(known));
    Assert.isFalse(
      AIRunMonitoringService.failure(
          'Workflow token budget exceeded. untrusted diagnostics'
        )
        .contains('untrusted')
    );
    Assert.isFalse(
      AIRunMonitoringService.failure('untrusted diagnostics')
        .contains('untrusted')
    );
  }
  @IsTest
  static void fieldDiagnostics() {
    String raw = proposal(file('docs/agentops-integration.md', 'Test message'));
    Assert.areEqual(1, AIChangeSet.parse(raw).files.size());
    Assert.areEqual(
      1,
      AIChangeSet.parse(
          raw.replace('"operation":', '"originalSha":null,"operation":')
        )
        .files.size()
    );
    Map<String, String> invalidFields = new Map<String, String>{
      'schemaVersion' => 'INVALID_SCHEMA_VERSION',
      'changeSetId' => 'INVALID_CHANGE_SET_ID',
      'summary' => 'MISSING_SUMMARY',
      'tests' => 'MISSING_TESTS',
      'limitations' => 'MISSING_LIMITATIONS',
      'commitMessage' => 'INVALID_COMMIT_MESSAGE',
      'files' => 'INVALID_FILE_COUNT'
    };
    for (String field : invalidFields.keySet()) {
      Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(
        raw
      );
      data.remove(field);
      try {
        AIChangeSet.parse(JSON.serialize(data));
        Assert.fail('Expected validation failure for ' + field);
      } catch (AIChangeSet.InvalidException e) {
        Assert.areEqual(invalidFields.get(field), e.getMessage());
        Assert.areEqual(
          AIChangeSet.guidance.get(e.getMessage()),
          AIToolLoop.failure(null, e.getMessage()).error
        );
      }
    }
    invalid(
      raw.replace('docs/agentops-integration.md', '../agentops-integration.md')
    );
    invalid(raw.replace('"test"', '"invalid slug"'));
    invalid(raw.replace('"Test"', '"' + 'x'.repeat(121) + '"'));
  }
  @IsTest
  static void xmlMustBeWellFormed() {
    String path = 'force-app/main/default/flexipages/A.flexipage-meta.xml';
    Assert.areEqual(
      1,
      AIChangeSet.parse(proposal(file(path, '<A><b>1</b></A>'))).files.size()
    );
    try {
      AIChangeSet.parse(proposal(file(path, '<A><b>1</b></b></A>')));
      Assert.fail('Broken XML must not reach an approval');
    } catch (AIChangeSet.InvalidException e) {
      Assert.areEqual('INVALID_XML', e.getMessage());
    }
  }
  @IsTest
  static void paths() {
    for (
      String path : new List<String>{
        '/new.md',
        '../new.md',
        'a/../new.md',
        'C:/new.md',
        'a//b.md',
        'a/./b.md',
        '.github/workflows/build.yml',
        'src/.env.json',
        'credentials.json',
        'key.pem',
        'new.png',
        'a\\b.md',
        'a./b.md',
        'src/secret.txt',
        'AGENTS.md',
        'docs/agents.md',
        'package.json',
        'package-lock.json',
        'sfdx-project.json',
        'eslint.config.js',
        'jest.config.js'
      }
    )
      invalid(proposal(file(path, 'new')));
  }
  @IsTest
  static void schema() {
    String item = file('doc.md', 'new');
    Assert.areEqual('new', AIChangeSet.parse(proposal(item)).files[0].content);
    invalid(proposal(item + ',' + item));
    invalid(proposal(item + ',' + file('DOC.md', 'conflict')));
    invalid(proposal(item.replace('CREATE', 'UPDATE')));
    invalid(proposal(item.replace('CREATE', 'MOVE')));
    invalid(proposal(file('doc.md', null)));
    invalid(proposal(file('doc.md', '-----BEGIN PRIVATE KEY-----')));
    invalid(proposal(item) + '{}');
    invalid(proposal(item).replace('"summary":', '"summary":"a","summary":'));
    invalid(
      proposal(item).replace('"summary":', '"approved":"yes","summary":')
    );
    invalid(proposal(item).replace('"Test"', '""'));
    invalid(proposal(item).removeEnd('}'));
    invalid(proposal(item.replace('CREATE', 'DELETE')));
    invalid(proposal(item.replace('CREATE', 'create')));
    invalid(
      proposal(file('file.txt', String.fromCharArray(new List<Integer>{ 0 })))
    );
    try {
      AIGitHubClient.git(
        new List<String>{ 'repos', 'org', 'demo', 'git', 'refs' },
        'POST',
        null,
        new AIGitHubClient.Response()
      );
      Assert.fail('Direct transport should be unavailable');
    } catch (AIChangeSet.InvalidException expected) {
      Assert.areEqual('PUBLICATION_REQUIRED', expected.getMessage());
    }
  }
  @IsTest
  static void bounds() {
    invalid(proposal(file('doc.md', 'é'.repeat(10001))));
    invalid(
      proposal(
        file('a.md', 'x'.repeat(18000)) +
          ',' +
          file('b.md', 'x'.repeat(18000)) +
          ',' +
          file('c.md', 'x'.repeat(18000))
      )
    );
    List<String> items = new List<String>();
    for (Integer i = 0; i < 6; i++)
      items.add(file('doc' + i + '.md', 'text'));
    invalid(proposal(String.join(items, ',')));
  }
}
