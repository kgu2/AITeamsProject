public with sharing class AIContextBudget {
  // Local safety ceilings. Model__c is a name, with no capability catalog.
  public static final Integer WINDOW = 120000, OUTPUT = 24000;
  // Measured requests hold 4.3 to 5.6 bytes for each token. Three leaves room for
  // text that splits into more tokens, such as hashes.
  private static final Integer TOKEN_BYTES = 3;
  public static final String REQUIRED = 'Required context and reserved output exceed the remaining budget. No model request sent.';
  public static final String RESOURCES = 'Insufficient resources to process required context. No model request sent.';
  public static Integer bytes(String value) {
    return value == null ? 0 : Blob.valueOf(value).size();
  }
  public static Boolean resources() {
    return Limits.getLimitHeapSize() - Limits.getHeapSize() > 2500000 &&
      Limits.getLimitCpuTime() - Limits.getCpuTime() > 1500 &&
      Limits.getCallouts() < Limits.getLimitCallouts();
  }
  // Charge escaped UTF-8 bytes separately to avoid copying the whole transcript.
  private static Integer weight(LLMRequest.ToolOutput item) {
    return bytes(JSON.serialize(item.output)) + bytes(item.callId) + 96;
  }
  public static Integer estimate(LLMRequest req) {
    Integer cost =
      1024 +
      bytes(req.model) +
      bytes(JSON.serialize(req.prompt)) +
      bytes(JSON.serialize(req.instructions)) +
      bytes(JSON.serialize(req.notice)) +
      bytes(JSON.serialize(req.responseFormat));
    if (req.tools != null)
      for (Map<String, Object> fn : req.tools)
        cost += bytes(JSON.serialize(fn)) + 64;
    if (req.history != null)
      for (LLMRequest.Turn turn : req.history) {
        cost += bytes(turn.continuation) + 64;
        for (LLMRequest.ToolOutput item : turn.results)
          cost += weight(item);
      }
    return tokens(cost);
  }
  public static Integer tokens(Integer bytes) {
    return (bytes + TOKEN_BYTES - 1) / TOKEN_BYTES;
  }
  public static String identity(AIToolLoop.Snapshot snap, String path) {
    return EncodingUtil.convertToHex(
      Crypto.generateDigest(
        'SHA-256',
        Blob.valueOf(
          JSON.serialize(
            new List<String>{
              String.valueOf(snap.projectId),
              snap.owner,
              snap.repo,
              snap.commitSha,
              path
            }
          )
        )
      )
    );
  }
  // Reuse the retained result itself, never a second copy of its content.
  public static String retained(AIToolLoop.State state, String key) {
    if (key == null)
      return null;
    for (LLMRequest.Turn turn : state.history)
      for (LLMRequest.ToolOutput item : turn.results)
        if (key.equals(item.fileKey))
          return item.callId;
    return null;
  }
  // Only replace completed, supplemental payloads. Keep every provider turn and ID.
  // The newest file and any file referenced by the latest batch remain available.
  // Counts bytes, both for the excess and for the result.
  public static Integer compact(AIToolLoop.State state, Integer excess) {
    if (excess <= 0 || state.history.isEmpty())
      return 0;
    Integer saved = 0;
    LLMRequest.Turn latest = state.history[state.history.size() - 1];
    Set<String> pinned = new Set<String>();
    for (LLMRequest.ToolOutput item : latest.results)
      if (item.sourceCallId != null)
        pinned.add(item.sourceCallId);
    for (String kind : new List<String>{ 'listing', 'file' }) {
      for (LLMRequest.Turn turn : state.history) {
        if (turn === latest && (!state.pending.isEmpty() || kind == 'file'))
          continue;
        for (LLMRequest.ToolOutput item : turn.results) {
          if (
            item.category != kind ||
            pinned.contains(item.callId) ||
            item.output.length() < 512
          )
            continue;
          Map<String, Object> summary = new Map<String, Object>{
            'compacted' => true,
            'truncated' => true,
            'path' => item.path,
            'commitSha' => state.commitSha,
            'message' => 'Earlier exploration omitted. Request the path again if needed.'
          };
          if (kind == 'listing') {
            Map<String, Object> envelope = (Map<String, Object>) JSON.deserializeUntyped(
              item.output
            );
            Object data = envelope.get('output');
            if (data instanceof Map<String, Object>) {
              Map<String, Object> fields = (Map<String, Object>) data;
              data = fields.get('entries') ?? fields.get('matches');
            }
            if (data instanceof List<Object>) {
              List<Object> preview = new List<Object>();
              for (Object entry : (List<Object>) data) {
                if (preview.size() == 3 || JSON.serialize(entry).length() > 350)
                  break;
                preview.add(entry);
              }
              summary.put('sample', preview);
            }
          }
          String replacement = JSON.serialize(summary);
          Integer delta =
            bytes(JSON.serialize(item.output)) -
            bytes(JSON.serialize(replacement));
          if (delta <= 0 || replacement.length() >= item.output.length())
            continue;
          state.chars -= item.output.length() - replacement.length();
          item.output = replacement;
          AIContextTrace.Activity record = state.activity?.get(item.callId);
          if (record != null) {
            record.compacted = true;
            state.events.add(
              'Compacted ' +
                record.tool +
                ' result from round ' +
                record.round +
                ' · ' +
                item.callId
            );
          }
          item.fileKey = null;
          item.category = null;
          state.seen.remove(item.signature);
          state.compactions = (state.compactions ?? 0) + 1;
          saved += delta;
          if (saved >= excess)
            return saved;
        }
      }
    }
    return saved;
  }
  public static Boolean fit(
    LLMRequest req,
    AIToolLoop.State state,
    Integer available
  ) {
    Integer cap = Math.min(WINDOW, available);
    req.maxOutputTokens = Math.min(OUTPUT, req.maxOutputTokens);
    Integer input = estimate(req);
    Integer excess = input + req.maxOutputTokens - cap;
    if (excess > 0) {
      Integer saved = compact(state, excess * TOKEN_BYTES) / TOKEN_BYTES;
      input -= saved;
      state.events.add(
        'Context pressure: saved ' + saved + ' estimated input tokens'
      );
    }
    state.lastEstimate = input;
    state.reservedOutput = req.maxOutputTokens;
    return req.maxOutputTokens >= 16 && input + req.maxOutputTokens <= cap;
  }
}
