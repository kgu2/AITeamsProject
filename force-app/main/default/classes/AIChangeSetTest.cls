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
        'src/secret.txt'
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
