/**
 * MirrorEmailAttachmentsToCase
 * --------------------------------------------------------------------
 * Email-to-Case links files to the EmailMessage but NOT to the parent
 * Case. This invocable creates parallel ContentDocumentLinks so reps
 * see attachments directly on the Case header.
 */
public with sharing class MirrorEmailAttachmentsToCase {

    public class Request {
        @InvocableVariable(required=true) public Id emailMessageId;
        @InvocableVariable(required=true) public Id caseId;
    }

    @InvocableMethod(
        label='Mirror Email Attachments to Case'
        description='Creates ContentDocumentLinks from EmailMessage attachments to the parent Case'
        callout=false
        category='Email-to-Case AI'
    )
    public static void mirror(List<Request> requests) {
        Set<Id> emailIds = new Set<Id>();
        Map<Id, Id> emailToCase = new Map<Id, Id>();
        for (Request r : requests) {
            emailIds.add(r.emailMessageId);
            emailToCase.put(r.emailMessageId, r.caseId);
        }

        // Read existing links on the Cases so we don't double-link
        Set<Id> caseIds = new Set<Id>(emailToCase.values());
        Set<Id> existingDocLinks = new Set<Id>();
        for (ContentDocumentLink l : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :caseIds
        ]) {
            existingDocLinks.add(l.ContentDocumentId);
        }

        List<ContentDocumentLink> toCreate = new List<ContentDocumentLink>();
        for (ContentDocumentLink l : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :emailIds
        ]) {
            if (existingDocLinks.contains(l.ContentDocumentId)) continue;
            Id parentCaseId = emailToCase.get(l.LinkedEntityId);
            if (parentCaseId == null) continue;
            toCreate.add(new ContentDocumentLink(
                ContentDocumentId = l.ContentDocumentId,
                LinkedEntityId    = parentCaseId,
                ShareType         = 'V'
            ));
        }
        if (!toCreate.isEmpty()) insert toCreate;
    }
}
