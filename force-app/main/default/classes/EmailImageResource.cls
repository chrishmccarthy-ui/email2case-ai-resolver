/**
 * EmailImageResource
 * --------------------------------------------------------------------
 * Apex-typed resource for the Parse_Email_Tables_Multimodal Flex prompt
 * template. Given an EmailMessage Id, returns multimodal markers that
 * Prompt Builder substitutes as image content blocks in the underlying
 * model call.
 *
 * IMPORTANT: the {!Image: ...} marker syntax used here matches the
 * multimodal rendering convention as of Spring '26. Verify against the
 * Prompt Builder inline help in your target org before deploying — the
 * exact marker tokens have evolved and may need to be adjusted.
 */
public with sharing class EmailImageResource {

    @TestVisible
    private static final Set<String> IMAGE_EXT =
        new Set<String>{'png','jpg','jpeg','gif','webp'};

    @TestVisible
    private static final Integer MAX_IMAGE_BYTES = 5 * 1024 * 1024; // 5 MB

    public class Request {
        @InvocableVariable(required=true
            label='Email Message Id'
            description='The EmailMessage record whose image attachments should be resolved')
        public Id emailMessageId;
    }

    public class Response {
        @InvocableVariable(label='Prompt')
        public String prompt;
    }

    @InvocableMethod(
        label='Get Email Image Attachments'
        description='Returns image attachments for multimodal prompt rendering'
        callout=false
        category='Email-to-Case AI'
    )
    public static List<Response> resolve(List<Request> requests) {
        List<Response> responses = new List<Response>();

        // Bulk gather email Ids
        Set<Id> emailIds = new Set<Id>();
        for (Request r : requests) {
            if (r.emailMessageId != null) emailIds.add(r.emailMessageId);
        }

        // Build email -> [ContentDocumentId] map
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

        // Get latest ContentVersion per ContentDocument, filtered to images
        Map<Id, ContentVersion> docToCv = new Map<Id, ContentVersion>();
        if (!allDocIds.isEmpty()) {
            for (ContentVersion cv : [
                SELECT Id, ContentDocumentId, Title, FileExtension, ContentSize
                FROM ContentVersion
                WHERE ContentDocumentId IN :allDocIds AND IsLatest = true
            ]) {
                String ext = normalizeExt(cv.FileExtension);
                if (!IMAGE_EXT.contains(ext)) continue;
                if (cv.ContentSize > MAX_IMAGE_BYTES) continue;
                docToCv.put(cv.ContentDocumentId, cv);
            }
        }

        // Build per-request response
        for (Request req : requests) {
            Response resp = new Response();
            List<Id> docs = emailToDocs.get(req.emailMessageId);
            if (docs == null || docs.isEmpty()) {
                resp.prompt = '[no image attachments]';
                responses.add(resp);
                continue;
            }

            List<String> markers = new List<String>();
            for (Id docId : docs) {
                ContentVersion cv = docToCv.get(docId);
                if (cv == null) continue;
                String ext = normalizeExt(cv.FileExtension);
                String mediaType = 'image/' + (ext == 'jpg' ? 'jpeg' : ext);
                String safeTitle = (cv.Title == null ? '' : cv.Title).replace('"', '\\"');
                markers.add('{!Image: ContentVersionId=' + cv.Id +
                            ', mediaType=' + mediaType +
                            ', alt="' + safeTitle + '"}');
            }
            resp.prompt = markers.isEmpty()
                ? '[no image attachments]'
                : String.join(markers, '\n');
            responses.add(resp);
        }

        return responses;
    }

    private static String normalizeExt(String ext) {
        return (ext == null ? '' : ext).toLowerCase();
    }
}
