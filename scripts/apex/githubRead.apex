// Replace both placeholders to enable the repository checks.
String owner = 'YOUR_OWNER';
String repo = 'YOUR_REPOSITORY';
AIGitHubService.Result r = AIGitHubService.getAuthenticatedUser();
System.debug('User ' + r.statusCode + ' ' + (r.error?.code ?? r.account?.login));
if (r.error == null) {
  r = AIGitHubService.getRateLimit();
  System.debug('Rate ' + r.statusCode + ' ' + (r.error?.code ?? 'OK') + ' remaining=' + r.rate?.remaining);
  if (owner != 'YOUR_OWNER' && repo != 'YOUR_REPOSITORY') {
    r = AIGitHubService.getRepository(owner, repo);
    String ref = r.repository?.default_branch;
    System.debug('Repository ' + r.statusCode + ' ' + (r.error?.code ?? r.repository?.full_name));
    if (r.error == null && String.isNotBlank(ref)) {
      r = AIGitHubService.listBranches(owner, repo);
      System.debug('Branches ' + r.statusCode + ' ' + (r.error?.code ?? 'OK') + ' count=' + r.branches?.size());
      r = AIGitHubService.listDirectoryContents(owner, repo, '', ref);
      System.debug('Root ' + r.statusCode + ' ' + (r.error?.code ?? 'OK') + ' count=' + r.entries?.size());
      r = AIGitHubService.getFileContents(owner, repo, 'README.md', ref);
      System.debug('README ' + r.statusCode + ' ' + (r.error?.code ?? 'OK') + ' bytes=' + r.file?.size);
      r = AIGitHubService.getRepositoryTree(owner, repo, ref, false);
      System.debug('Tree ' + r.statusCode + ' ' + (r.error?.code ?? 'OK') + ' count=' + r.tree?.tree?.size());
    }
  }
}
