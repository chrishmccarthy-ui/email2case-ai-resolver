/**
 * EmailPdfResource
 * --------------------------------------------------------------------
 * Apex-typed resource for Parse_Email_Tables_Multimodal. Given an
 * EmailMessage Id, returns {!Document: ...} markers for any PDF
 * attachments, which Prompt Builder substitutes as document content
 * blocks in the underlying multimodal model call.
 *
 * Limits enforced:
 *   - Max 32 MB per PDF (Anthropic API ceiling)
 *   - Files exceeding the limit are skipped, not failed
 */
public with sharing class EmailPdfResource {

    @TestVisible
    private static final Integer MAX_PDF_BYTES = 32 * 1024 * 1024; // 32 MB

    public class Request {
        @InvocableVariable(required=true
            label='Email Message Id'
            description='The EmailMessage record whose PDF attachments should be resolved')
        public Id emailMessageId;
    }

    public class Response {
        @InvocableVariable(label='Prompt')
        public String prompt;
    }

    @InvocableMethod(
        label='Get Email PDF Attachments'
        description='Returns PDF attachments for multimodal prompt rendering'
        callout=false
        category='Email-to-Case AI'
    )
    public static List<Response> resolve(List<Request> requests) {
        List<Response> responses = new List<Response>();

        Set<Id> emailIds = new Set<Id>();
        for (Request r : requests) {
            if (r.emailMessageId != null) emailIds.add(r.emailMessageId);
        }

        Map<Id, List<Id>> emailToDocs = new Map<Id, List<Id>>();
        Set<Id> allDocIds = new Set<Id>();
        for (ContentDocumentLink link : [
            SELECT LinkedEntityId, ContentDocumentId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :emailIds
        ]) {
            allDocIds.add(link.ContentDocumentId);
            if (!emailToDocs.containsKey(link.LinkedEntityId)) {
                emailToDocs.put(link.LinkedEntityId, new List<Id>());
            }
            emailToDocs.get(link.LinkedEntityId).add(link.ContentDocumentId);
        }

        Map<Id, ContentVersion> docToCv = new Map<Id, ContentVersion>();
        if (!allDocIds.isEmpty()) {
            for (ContentVersion cv : [
                SELECT Id, ContentDocumentId, Title, FileExtension, ContentSize
                FROM ContentVersion
                WHERE ContentDocumentId IN :allDocIds AND IsLatest = true
            ]) {
                String ext = (cv.FileExtension == null ? '' : cv.FileExtension).toLowerCase();
                if (ext != 'pdf') continue;
                if (cv.ContentSize > MAX_PDF_BYTES) continue;
                docToCv.put(cv.ContentDocumentId, cv);
            }
        }

        for (Request req : requests) {
            Response resp = new Response();
            List<Id> docs = emailToDocs.get(req.emailMessageId);
            if (docs == null || docs.isEmpty()) {
                resp.prompt = '[no PDF attachments]';
                responses.add(resp);
                continue;
            }

            List<String> markers = new List<String>();
            for (Id docId : docs) {
                ContentVersion cv = docToCv.get(docId);
                if (cv == null) continue;
                String safeTitle = (cv.Title == null ? '' : cv.Title).replace('"', '\\"');
                markers.add('{!Document: ContentVersionId=' + cv.Id +
                            ', mediaType=application/pdf' +
                            ', alt="' + safeTitle + '"}');
            }
            resp.prompt = markers.isEmpty()
                ? '[no PDF attachments]'
                : String.join(markers, '\n');
            responses.add(resp);
        }

        return responses;
    }
}
