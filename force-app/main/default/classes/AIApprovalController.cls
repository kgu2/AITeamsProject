public with sharing class AIApprovalController {
  @AuraEnabled
  public static String publication(Id approvalId) {
    AIApprovalService.getApproval(approvalId);
    return AIGitPublication.review(approvalId);
  }
  @AuraEnabled
  public static void publishChanges(Id approvalId, Boolean cancel) {
    try {
      AIApprovalService.getApproval(approvalId);
      AIGitPublication.start(approvalId, cancel);
    } catch (AIChangeSet.InvalidException e) {
      throw problem(
        new AIApprovalService.ApprovalException(
          AIPublicationGate.explain(e.getMessage())
        )
      );
    } catch (Exception e) {
      throw problem(e);
    }
  }
  @AuraEnabled
  public static AIApprovalPage inbox(
    String status,
    String search,
    Datetime cursorTime,
    Id cursorId
  ) {
    try {
      return AIApprovalService.inbox(status, search, cursorTime, cursorId);
    } catch (Exception e) {
      throw problem(e);
    }
  }
  @AuraEnabled
  public static AI_Step_Run__c linkedStep(Id runId, Id stepId) {
    try {
      return [
        SELECT Id, Node_Type__c, Status__c
        FROM AI_Step_Run__c
        WHERE Run__c = :runId AND Id = :stepId AND Node_Type__c = 'approval'
        WITH USER_MODE
      ];
    } catch (Exception e) {
      throw problem(e);
    }
  }
  private static AuraHandledException problem(Exception e) {
    String message = e instanceof AIApprovalService.ApprovalException
      ? e.getMessage()
      : 'Review unavailable. Check your access and refresh the run.';
    AuraHandledException handled = new AuraHandledException(message);
    handled.setMessage(message);
    return handled;
  }

  // The waiting marker and completed output both identify an exact approval.
  // Never select the newest approval for a run or infer one from the node name.
  private static AI_Step_Run__c gate(Id stepId) {
    return [
      SELECT
        Id,
        Name,
        Run__c,
        Run__r.Name,
        Run__r.Active_Execution_Key__c,
        Node_Key__c,
        Attempt_Number__c,
        Sequence__c,
        Output__c
      FROM AI_Step_Run__c
      WHERE Id = :stepId AND Node_Type__c = 'approval'
      WITH USER_MODE
    ];
  }
  private static Id linkedId(AI_Step_Run__c step) {
    if (step.Output__c != null) {
      Map<String, Object> envelope = (Map<String, Object>) JSON.deserializeUntyped(
        step.Output__c
      );
      return (Id) ((Map<String, Object>) envelope.get('result'))
        .get('approvalId');
    }
    String marker = step.Run__r.Active_Execution_Key__c;
    return marker != null && marker.startsWith('approval:')
      ? (Id) marker.substringAfter(':')
      : null;
  }
  private static AI_Approval__c bound(AI_Step_Run__c step, Id approvalId) {
    if (approvalId == null || approvalId != linkedId(step))
      throw new AIApprovalService.ApprovalException(
        'Review changed. Refresh the run.'
      );
    AI_Approval__c row = AIApprovalService.getApproval(approvalId);
    if (row.Step_Run__c != step.Id || row.Run__c != step.Run__c)
      throw new AIApprovalService.ApprovalException(
        'Approval not found or inaccessible.'
      );
    return row;
  }
  private static Set<Id> manifest(AI_Approval__c row, AIApprovalReview dto) {
    if (row.Context_JSON__c == null)
      throw new AIApprovalService.ApprovalException(
        'Review context is unavailable.'
      );
    Map<String, Object> context = (Map<String, Object>) JSON.deserializeUntyped(
      row.Context_JSON__c
    );
    if (dto != null) {
      AIApprovalService.Evidence evidence = (AIApprovalService.Evidence) JSON.deserialize(
        row.Context_JSON__c,
        AIApprovalService.Evidence.class
      );
      dto.targets = evidence.targets;
      dto.escalation = evidence.escalation;
    }
    if (dto != null && context.get('maxRevisions') != null) {
      dto.targetAgent = (String) context.get('targetAgent');
      dto.targetStepId = (Id) context.get('targetStepId');
      dto.maxRevisions = (Integer) context.get('maxRevisions');
      dto.revisionNumber = (Integer) context.get('revisionNumber');
      dto.remainingRevisions = Math.max(
        0,
        dto.maxRevisions - dto.revisionNumber
      );
    }
    if (context.get('sourceStepIds') == null)
      return null;
    Set<Id> ids = new Set<Id>();
    for (Object item : (List<Object>) context.get('sourceStepIds'))
      ids.add((Id) item);
    return ids;
  }
  @AuraEnabled
  public static AIApprovalReview review(Id stepId) {
    try {
      AI_Step_Run__c step = gate(stepId);
      Id approvalId = linkedId(step);
      if (approvalId == null)
        return null;
      AIApprovalReview dto = new AIApprovalReview();
      dto.approval = bound(step, approvalId);
      AI_Approval__c names = [
        SELECT Name, Assigned_To__r.Name, Decision_By__r.Name
        FROM AI_Approval__c
        WHERE Id = :approvalId
        WITH USER_MODE
      ];
      if (step.Output__c != null) {
        Map<String, Object> decision = (Map<String, Object>) ((Map<String, Object>) JSON.deserializeUntyped(
            step.Output__c
          ))
          .get('result');
        dto.selectedCategory = (String) decision.get('category');
        dto.selectedTarget = (String) decision.get('target');
      }
      dto.approvalName = names.Name;
      dto.reviewer = names.Assigned_To__r?.Name;
      dto.decidedBy = names.Decision_By__r?.Name;
      dto.runName = step.Run__r.Name;
      dto.stepName =
        step.Name +
        ' · ' +
        step.Node_Key__c +
        ' · Attempt ' +
        step.Attempt_Number__c;
      dto.canDecide =
        dto.approval.Status__c == 'Pending' &&
        AIApprovalService.validateApprover(approvalId);
      // Older acyclic runs predate manifests and have no revised outputs.
      Set<Id> allowed = manifest(dto.approval, dto);
      dto.sources = new List<AI_Step_Run__c>();
      for (AI_Step_Run__c item : [
        SELECT Id, Node_Key__c, Sequence__c, Attempt_Number__c, Completed_At__c
        FROM AI_Step_Run__c
        WHERE
          Run__c = :step.Run__c
          AND Node_Type__c = 'agent'
          AND Status__c = 'Completed'
          AND Sequence__c < :step.Sequence__c
        WITH USER_MODE
        ORDER BY Sequence__c DESC
      ])
        if (allowed == null || allowed.contains(item.Id))
          dto.sources.add(item);
      return dto;
    } catch (Exception e) {
      throw problem(e);
    }
  }

  @AuraEnabled
  public static AIApprovalOutput deliverable(
    Id stepId,
    Id approvalId,
    Id sourceId
  ) {
    try {
      AI_Step_Run__c step = gate(stepId);
      AI_Approval__c row = bound(step, approvalId);
      Set<Id> allowed = manifest(row, null);
      if (allowed != null && !allowed.contains(sourceId))
        throw new AIApprovalService.ApprovalException(
          'This deliverable is outside the selected review.'
        );
      AI_Step_Run__c source = [
        SELECT Id, Output__c
        FROM AI_Step_Run__c
        WHERE
          Id = :sourceId
          AND Run__c = :step.Run__c
          AND Node_Type__c = 'agent'
          AND Status__c = 'Completed'
          AND Sequence__c < :step.Sequence__c
        WITH USER_MODE
      ];
      Map<String, Object> data = AIRunMonitoringService.inspect(
        step.Run__c,
        source.Id
      );
      AIApprovalOutput result = new AIApprovalOutput();
      ContentVersion file = (ContentVersion) data.get('outputFile');
      if (file == null) {
        Map<String, Object> envelope = (Map<String, Object>) JSON.deserializeUntyped(
          source.Output__c
        );
        Map<String, Object> payload = (Map<String, Object>) envelope.get(
          'result'
        );
        if (payload != null && payload.get('versionId') == null)
          result.body = (String) data.get('output');
        return result;
      }
      Map<String, Object> context = (Map<String, Object>) JSON.deserializeUntyped(
        row.Context_JSON__c
      );
      List<Object> refs = (List<Object>) context.get('artifactIds');
      if (!refs.contains(String.valueOf(file.ContentDocumentId)))
        return result;
      // Native document previews can switch to a newer version. Pin this read
      // and the Salesforce download link to the version in the step envelope.
      ContentVersion exact = [
        SELECT Id, Title, ContentSize, VersionData
        FROM ContentVersion
        WHERE Id = :file.Id AND ContentDocumentId = :file.ContentDocumentId
        WITH USER_MODE
      ];
      String text = exact.VersionData.toString();
      if (AIApprovalService.sensitive(text))
        return result;
      result.body = text;
      result.versionId = exact.Id;
      result.title = exact.Title;
      result.bytes = exact.ContentSize;
      return result;
    } catch (Exception e) {
      throw problem(e);
    }
  }

  @AuraEnabled
  public static void decide(
    Id stepId,
    Id approvalId,
    String action,
    String comments,
    String category,
    String identity
  ) {
    try {
      bound(gate(stepId), approvalId);
      if ('approve'.equals(action))
        AIApprovalService.approve(approvalId, comments, identity ?? '');
      else if ('reject'.equals(action))
        AIApprovalService.reject(approvalId, comments);
      else if ('requestChanges'.equals(action))
        AIApprovalService.requestChanges(approvalId, comments, category);
      else
        throw new AIApprovalService.ApprovalException(
          'Choose a supported review decision.'
        );
    } catch (Exception e) {
      throw problem(e);
    }
  }
}
