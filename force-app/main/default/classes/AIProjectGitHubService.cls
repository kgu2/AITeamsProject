public with sharing class AIProjectGitHubService {
  public class InvalidRequestException extends Exception {
    public Boolean configurationRequired = false;
  }
  public class Context {
    public String revision;
    public String owner;
    public String repo;
    public String branch;
    private Context(AI_Project__c p) {
      revision = version(p);
      owner = p.GitHub_Owner__c;
      repo = p.GitHub_Repository__c;
      branch = p.GitHub_Target_Branch__c ?? p.GitHub_Default_Branch__c;
    }
  }
  private static AI_Project__c pending;
  private static Boolean validBranch(String name) {
    if (
      String.isBlank(name) ||
      name.length() > 255 ||
      name.startsWith('-') ||
      name.endsWith('.') ||
      name.contains('..') ||
      name.contains('@{') ||
      name.contains('//') ||
      name.endsWith('/') ||
      name.startsWith('/') ||
      name.contains('\\') ||
      Pattern.compile('[\\x00-\\x20\\x7f~^:?*\\[]').matcher(name).find()
    )
      return false;
    for (String part : name.split('/'))
      if (part.startsWith('.') || part.endsWith('.lock'))
        return false;
    return true;
  }
  private static String problem(AI_Project__c p) {
    String owner = p.GitHub_Owner__c, repo = p.GitHub_Repository__c;
    if (p.GitHub_Enabled__c && (String.isBlank(owner) || String.isBlank(repo)))
      return 'Enter both repository owner and repository name.';
    if (
      owner != null &&
      (!AIGitHubService.validRepository(owner, 'repo') ||
      owner.startsWith('-') ||
      owner.endsWith('-') ||
      owner.contains('--'))
    )
      return 'Enter a GitHub owner name without a URL.';
    if (repo != null && !AIGitHubService.validRepository('org', repo))
      return 'Enter only the repository name, without a URL.';
    if (
      p.GitHub_Target_Branch__c != null &&
      !validBranch(p.GitHub_Target_Branch__c)
    )
      return 'Enter a valid branch name such as release/v1.';
    return null;
  }
  private static String config(AI_Project__c p) {
    return JSON.serialize(
      new List<Object>{
        p.GitHub_Enabled__c,
        p.GitHub_Owner__c,
        p.GitHub_Repository__c,
        p.GitHub_Target_Branch__c
      }
    );
  }
  public static void beforeWrite(
    List<AI_Project__c> rows,
    Map<Id, AI_Project__c> prior
  ) {
    for (AI_Project__c p : rows) {
      AI_Project__c old = prior?.get(p.Id);
      if (old == null || !config(old).equals(config(p)))
        p.CI_Config__c = null;
      else if (!AICiConfig.permitted(p))
        p.CI_Config__c = old.CI_Config__c;
      String issue = problem(p);
      if (issue != null) {
        p.addError(issue);
        continue;
      }
      if (old == null || !config(old).equals(config(p))) {
        p.GitHub_Connection_Status__c = p.GitHub_Enabled__c
          ? 'Not Verified'
          : 'Not Configured';
        p.GitHub_Default_Branch__c = null;
        p.GitHub_Last_Connection_Check__c = null;
      } else {
        // Only a one-use verification result can replace trusted values.
        AI_Project__c source = old;
        if (pending != null && pending.Id == p.Id) {
          source = pending;
          pending = null;
        }
        p.GitHub_Default_Branch__c = source.GitHub_Default_Branch__c;
        p.GitHub_Connection_Status__c = source.GitHub_Connection_Status__c;
        p.GitHub_Last_Connection_Check__c = source.GitHub_Last_Connection_Check__c;
      }
    }
  }
  private static String version(AI_Project__c p) {
    return EncodingUtil.convertToHex(
      Crypto.generateDigest(
        'SHA-256',
        Blob.valueOf(
          JSON.serialize(
            new List<Object>{
              p.Id,
              config(p),
              // Only settings that affect a run. A new name or budget must not stop it.
              AICiConfig.read(p.Id),
              p.GitHub_Connection_Status__c,
              p.GitHub_Last_Connection_Check__c,
              p.GitHub_Default_Branch__c
            }
          )
        )
      )
    );
  }
  private static AI_Project__c read(Id recordId, Boolean lockRow) {
    String query =
      'SELECT Id,GitHub_Owner__c,GitHub_Repository__c,GitHub_Enabled__c,GitHub_Target_Branch__c,GitHub_Default_Branch__c,GitHub_Repository_URL__c,GitHub_Last_Connection_Check__c,GitHub_Connection_Status__c FROM AI_Project__c WHERE Id=:recordId' +
      (lockRow ? ' FOR UPDATE' : '');
    List<AI_Project__c> rows = Database.queryWithBinds(
      query,
      new Map<String, Object>{ 'recordId' => recordId },
      AccessLevel.USER_MODE
    );
    if (rows.isEmpty())
      throw new InvalidRequestException(
        'Project unavailable. Check record access.'
      );
    return rows[0];
  }
  public static Boolean editable(Id recordId) {
    if (
      !AI_Project__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .isUpdateable() ||
      !AI_Project__c.GitHub_Owner__c.getDescribe().isUpdateable() ||
      !AI_Project__c.GitHub_Repository__c.getDescribe().isUpdateable() ||
      !AI_Project__c.GitHub_Target_Branch__c.getDescribe().isUpdateable() ||
      !AI_Project__c.GitHub_Enabled__c.getDescribe().isUpdateable()
    )
      return false;
    return ![
        SELECT RecordId
        FROM UserRecordAccess
        WHERE
          UserId = :UserInfo.getUserId()
          AND RecordId = :recordId
          AND HasEditAccess = TRUE
        WITH SYSTEM_MODE
      ]
      .isEmpty();
  }
  public static AI_Project__c checked(
    Id recordId,
    String expected,
    Boolean lockRow,
    Boolean requireEnabled
  ) {
    AI_Project__c p = read(recordId, lockRow);
    if (!editable(recordId))
      throw new InvalidRequestException('Project edit access is required.');
    if (!version(p).equals(expected))
      throw new InvalidRequestException(
        'Project changed. Reload saved settings before continuing.'
      );
    if (requireEnabled && (!p.GitHub_Enabled__c || problem(p) != null))
      throw new InvalidRequestException(
        'Enable and save a valid GitHub configuration first.'
      );
    return p;
  }
  public static Map<String, Object> load(Id recordId) {
    AI_Project__c p = read(recordId, false);
    return new Map<String, Object>{
      'enabled' => p.GitHub_Enabled__c,
      'owner' => p.GitHub_Owner__c,
      'repo' => p.GitHub_Repository__c,
      'target' => p.GitHub_Target_Branch__c,
      'defaultBranch' => p.GitHub_Default_Branch__c,
      'url' => p.GitHub_Repository_URL__c,
      'status' => p.GitHub_Connection_Status__c,
      'checked' => p.GitHub_Last_Connection_Check__c,
      'version' => version(p),
      'ciPolicies' => JSON.serialize(AICiConfig.settings(recordId)),
      'canManageCI' => FeatureManagement.checkPermission(
        'Manage_AI_Workflows'
      ) && editable(recordId),
      'canEdit' => editable(recordId)
    };
  }
  public static Context resolve(Id recordId) {
    AI_Project__c p = read(recordId, false);
    if (
      !p.GitHub_Enabled__c ||
      problem(p) != null ||
      p.GitHub_Connection_Status__c != 'Connected' ||
      String.isBlank(p.GitHub_Default_Branch__c)
    ) {
      InvalidRequestException issue = new InvalidRequestException(
        'Test the enabled repository and branch before use.'
      );
      issue.configurationRequired = true;
      throw issue;
    }
    return new Context(p);
  }
  private static String clean(String value) {
    return String.isBlank(value) ? null : value.trim();
  }
  public static Map<String, Object> save(
    Id recordId,
    String expected,
    Boolean enabled,
    String owner,
    String repo,
    String target
  ) {
    checked(recordId, expected, true, false);
    AI_Project__c patch = new AI_Project__c(
      Id = recordId,
      GitHub_Enabled__c = enabled == true,
      GitHub_Owner__c = clean(owner),
      GitHub_Repository__c = clean(repo),
      GitHub_Target_Branch__c = clean(target)
    );
    String issue = problem(patch);
    if (issue != null)
      throw new InvalidRequestException(issue);
    update as user patch;
    return load(recordId);
  }
  private static String failure(String resource, AIGitHubService.Result r) {
    return r.error == null
      ? null
      : resource + ' check failed (' + r.error.code + '). ' + r.error.message;
  }
  public static Map<String, Object> branches(Id recordId, String expected) {
    AI_Project__c p = checked(recordId, expected, false, true);
    AIGitHubService.Result r = AIGitHubService.listBranches(
      p.GitHub_Owner__c,
      p.GitHub_Repository__c,
      1,
      100,
      3
    );
    checked(recordId, expected, false, true);
    List<String> names = new List<String>();
    if (r.error == null)
      for (AIGitHubService.Branch b : r.branches)
        names.add(b.name);
    return new Map<String, Object>{
      'names' => names,
      'more' => r.nextPage != null,
      'error' => failure('Branches', r)
    };
  }
  public static Map<String, Object> verify(Id recordId, String expected) {
    AI_Project__c p = checked(recordId, expected, false, true);
    Context ctx = new Context(p);
    AIGitHubService.Result repo = AIGitHubService.getRepository(
      ctx.owner,
      ctx.repo
    );
    String issue = failure('Repository', repo);
    String actual = repo.repository?.default_branch;
    if (issue == null && !validBranch(actual))
      issue = 'Missing or unsupported default branch.';
    if (issue == null) {
      String branch = p.GitHub_Target_Branch__c ?? actual;
      issue = failure(
        'Target branch',
        AIGitHubService.getBranch(ctx.owner, ctx.repo, branch)
      );
    }
    // No locks or writes before either callout. Recheck edit rights and the exact saved revision.
    checked(recordId, expected, true, true);
    AI_Project__c patch = new AI_Project__c(
      Id = recordId,
      GitHub_Default_Branch__c = issue == null ? actual : null,
      GitHub_Connection_Status__c = issue == null ? 'Connected' : 'Failed',
      GitHub_Last_Connection_Check__c = System.now()
    );
    pending = patch;
    try {
      update as system patch;
    } finally {
      pending = null;
    }
    Map<String, Object> result = load(recordId);
    result.put('error', issue);
    return result;
  }
}
