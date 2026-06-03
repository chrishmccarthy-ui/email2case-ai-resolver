/**
 * EmailTextAttachmentResource
 * --------------------------------------------------------------------
 * Apex-typed resource for Parse_Email_Tables_Multimodal. Concatenates
 * text-extractable attachments (csv, log, txt, json, xml, tsv) into a
 * single string for inclusion as plain text in the prompt body.
 *
 * Per-file content is capped at 20K characters and total payload at
 * 100K characters to leave room for HTML body and image/PDF blocks.
 * Large CSVs should go through CsvChunkedReader instead — this class
 * is for small supporting files only.
 */
public with sharing class EmailTextAttachmentResource {

    @TestVisible
    private static final Set<String> TEXT_EXT =
        new Set<String>{'csv','txt','log','json','xml','tsv'};

    @TestVisible private static final Integer PER_FILE_CAP   = 20000;
    @TestVisible private static final Integer TOTAL_CAP      = 100000;

    public class Request {
        @InvocableVariable(required=true
            label='Email Message Id'
            description='The EmailMessage record whose text attachments should be concatenated')
        public Id emailMessageId;
    }

    public class Response {
        @InvocableVariable(label='Prompt')
        public String prompt;
    }

    @InvocableMethod(
        label='Get Email Text Attachments'
        description='Concatenates small text attachments for prompt inclusion'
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
                SELECT Id, ContentDocumentId, Title, FileExtension, ContentSize, VersionData
                FROM ContentVersion
                WHERE ContentDocumentId IN :allDocIds AND IsLatest = true
            ]) {
                String ext = (cv.FileExtension == null ? '' : cv.FileExtension).toLowerCase();
                if (!TEXT_EXT.contains(ext)) continue;
                docToCv.put(cv.ContentDocumentId, cv);
            }
        }

        for (Request req : requests) {
            Response resp = new Response();
            List<Id> docs = emailToDocs.get(req.emailMessageId);
            if (docs == null || docs.isEmpty()) {
                resp.prompt = '[no text attachments]';
                responses.add(resp);
                continue;
            }

            String combined = '';
            for (Id docId : docs) {
                ContentVersion cv = docToCv.get(docId);
                if (cv == null) continue;
                if (combined.length() >= TOTAL_CAP) break;

                String body;
                try {
                    body = cv.VersionData.toString();
                } catch (Exception ex) {
                    body = '[could not decode: ' + ex.getMessage() + ']';
                }
                if (body.length() > PER_FILE_CAP) {
                    body = body.substring(0, PER_FILE_CAP) + '\n[TRUNCATED]';
                }

                String chunk = '\n\n=== ' + cv.Title + '.' +
                               (cv.FileExtension == null ? '' : cv.FileExtension) +
                               ' ===\n' + body;

                Integer remaining = TOTAL_CAP - combined.length();
                if (chunk.length() > remaining) chunk = chunk.substring(0, remaining);
                combined += chunk;
            }

            resp.prompt = String.isBlank(combined)
                ? '[no readable text attachments]'
                : combined;
            responses.add(resp);
        }

        return responses;
    }
}
