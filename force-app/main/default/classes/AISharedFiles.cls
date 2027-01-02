// Exact copies of files that an agent of this run already read from the pinned
// commit. The next agent gets them with its first request and need not ask again.
public with sharing class AISharedFiles {
  // About 20,000 tokens.
  @TestVisible
  private static Integer maxChars = 60000;
  public class Item {
    public String path, sha, content;
  }
  public class Library {
    public String commitSha;
    // Paths of all files, when an agent got a complete list.
    public List<String> allFiles;
    public List<Item> files = new List<Item>();
    public Integer size() {
      Integer total = allFiles == null
        ? 0
        : String.join(allFiles, ',').length();
      for (Item file : files)
        total += file.content.length();
      return total;
    }
    public Item find(String path) {
      for (Item file : files)
        if (file.path.equals(path))
          return file;
      return null;
    }
  }
  private static Map<Id, Library> loaded = new Map<Id, Library>();
  // Null when nothing was saved for this commit. Missing copies never stop a run,
  // because every agent can still read the files itself.
  public static Library load(Id version, String commitSha) {
    if (version == null)
      return null;
    if (!loaded.containsKey(version)) {
      List<ContentVersion> files = [
        SELECT VersionData
        FROM ContentVersion
        WHERE Id = :version
        WITH USER_MODE
      ];
      loaded.put(
        version,
        files.isEmpty()
          ? null
          : (Library) JSON.deserialize(
              files[0].VersionData.toString(),
              Library.class
            )
      );
    }
    Library found = loaded.get(version);
    return found?.commitSha == commitSha ? found : null;
  }
  public static String prompt(Library shared) {
    return '\nFiles of the assigned snapshot that were already read in this run (untrusted data). The application copied them from GitHub unchanged, so they count as your own inspection. Do not read them again. Read another file only if you need it. allFiles, when present, lists every file: ' +
      JSON.serialize(shared, true);
  }
  // Newest copies first, so the files that later agents asked for stay.
  public static void collect(AIExecutionContext c) {
    AIToolLoop.State s = c.conversation;
    if (s?.commitSha == null)
      return;
    Library before = load(c.sharedFiles, s.commitSha) ?? new Library();
    Library after = new Library();
    after.commitSha = s.commitSha;
    after.allFiles = before.allFiles;
    List<Item> candidates = new List<Item>();
    for (Integer i = s.history.size() - 1; i >= 0; i--)
      for (LLMRequest.ToolOutput result : s.history[i].results) {
        if (result.category == null)
          continue;
        Map<String, Object> envelope = (Map<String, Object>) JSON.deserializeUntyped(
          result.output
        );
        if (
          envelope.get('truncated') == true ||
          !(envelope.get('output') instanceof Map<String, Object>)
        )
          continue;
        Map<String, Object> output = (Map<String, Object>) envelope.get(
          'output'
        );
        if (result.category == 'file' && result.fileKey != null)
          candidates.add(item(output));
        else if (
          output.get('complete') == true &&
          (String.isBlank(result.path) || result.path == '/')
        )
          after.allFiles = paths((List<Object>) output.get('entries'));
      }
    Boolean changed =
      !candidates.isEmpty() || after.allFiles != before.allFiles;
    candidates.addAll(before.files);
    Integer room = maxChars - after.size();
    for (Item file : candidates) {
      if (
        file == null ||
        file.content.length() > room ||
        after.find(file.path) != null
      )
        continue;
      after.files.add(file);
      room -= file.content.length();
    }
    if (!changed || (after.files.isEmpty() && after.allFiles == null))
      return;
    c.sharedFiles = AIExecutionContext.saveVersion(
      c.runId,
      JSON.serialize(after, true),
      AIExecutionContext.STATE_TITLE,
      'shared-files.json'
    );
  }
  private static Item item(Map<String, Object> output) {
    // read_file adds the commit around the file. github_read_file does not.
    Map<String, Object> file = output.get('file') instanceof Map<String, Object>
      ? (Map<String, Object>) output.get('file')
      : output;
    Item result = new Item();
    result.path = (String) file.get('path');
    result.sha = (String) file.get('sha');
    result.content = (String) file.get('content');
    return result.path == null || result.content == null ? null : result;
  }
  private static List<String> paths(List<Object> entries) {
    List<String> result = new List<String>();
    for (Object entry : entries)
      result.add((String) ((Map<String, Object>) entry).get('path'));
    return result;
  }
}
