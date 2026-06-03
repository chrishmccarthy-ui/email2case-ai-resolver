/**
 * EmailAttachmentExtractor
 * --------------------------------------------------------------------
 * Inspects EmailMessage attachments and returns:
 *   - attachment count
 *   - file names
 *   - ContentVersion Ids split by type (images, PDFs)
 *   - concatenated text from CSV/log/txt files
 *   - flag for whether multimodal processing is needed
 *
 * Used by the flow to decide whether to run the standard prompt
 * template synchronously or to enqueue MultimodalParseQueueable.
 */
public with sharing class EmailAttachmentExtractor {

    private static final Integer MAX_TEXT_PER_FILE = 50000;
    private static final Set<String> TEXT_EXT =
        new Set<String>{'csv','txt','log','json','xml','tsv','html','htm'};
    private static final Set<String> IMAGE_EXT =
        new Set<String>{'png','jpg','jpeg','gif','webp'};

    public class Request {
        @InvocableVariable(required=true) public Id emailMessageId;
    }

    public class Response {
        @InvocableVariable public Integer attachmentCount;
        @InvocableVariable public List<String> fileNames;
        @InvocableVariable public String  extractedText;
        @InvocableVariable public List<Id> imageVersionIds;
        @InvocableVariable public List<Id> pdfVersionIds;
        @InvocableVariable public List<String> unsupported;
        @InvocableVariable public Boolean requiresMultimodal;
        @InvocableVariable public Boolean hasLargeCsv;
        @InvocableVariable public Id largeCsvVersionId;
    }

    @InvocableMethod(
        label='Extract Email Attachments'
        description='Inspects and routes EmailMessage attachments by type'
        callout=false
        category='Email-to-Case AI'
    )
    public static List<Response> extract(List<Request> requests) {
        Set<Id> emailIds = new Set<Id>();
        for (Request r : requests) emailIds.add(r.emailMessageId);

        Map<Id, List<Id>> emailToDocs = new Map<Id, List<Id>>();
        Set<Id> docIds = new Set<Id>();
        for (ContentDocumentLink l : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :emailIds
        ]) {
            docIds.add(l.ContentDocumentId);
            if (!emailToDocs.containsKey(l.LinkedEntityId)) {
                emailToDocs.put(l.LinkedEntityId, new List<Id>());
            }
            emailToDocs.get(l.LinkedEntityId).add(l.ContentDocumentId);
        }

        Map<Id, ContentVersion> docToCv = new Map<Id, ContentVersion>();
        if (!docIds.isEmpty()) {
            for (ContentVersion cv : [
                SELECT Id, ContentDocumentId, Title, FileExtension, ContentSize, VersionData
                FROM ContentVersion
                WHERE ContentDocumentId IN :docIds AND IsLatest = true
            ]) {
                docToCv.put(cv.ContentDocumentId, cv);
            }
        }

        List<Response> out = new List<Response>();
        for (Request req : requests) {
            Response resp = new Response();
            resp.fileNames = new List<String>();
            resp.imageVersionIds = new List<Id>();
            resp.pdfVersionIds = new List<Id>();
            resp.unsupported = new List<String>();
            resp.extractedText = '';
            resp.attachmentCount = 0;
            resp.requiresMultimodal = false;
            resp.hasLargeCsv = false;

            List<Id> docs = emailToDocs.get(req.emailMessageId);
            if (docs == null) { out.add(resp); continue; }

            for (Id docId : docs) {
                ContentVersion cv = docToCv.get(docId);
                if (cv == null) continue;
                String ext = (cv.FileExtension == null ? '' : cv.FileExtension).toLowerCase();
                resp.attachmentCount++;
                resp.fileNames.add(cv.Title + '.' + ext);

                if (TEXT_EXT.contains(ext)) {
                    // Big CSV gets flagged for chunked processing instead
                    if (ext == 'csv' && cv.ContentSize > 5 * 1024 * 1024) {
                        resp.hasLargeCsv = true;
                        resp.largeCsvVersionId = cv.Id;
                        continue;
                    }
                    String body;
                    try {
                        body = cv.VersionData.toString();
                    } catch (Exception e) {
                        body = '[decode error: ' + e.getMessage() + ']';
                    }
                    if (body.length() > MAX_TEXT_PER_FILE) {
                        body = body.substring(0, MAX_TEXT_PER_FILE) + '\n[TRUNCATED]';
                    }
                    resp.extractedText += '\n\n=== ' + cv.Title + '.' + ext + ' ===\n' + body;
                } else if (IMAGE_EXT.contains(ext)) {
                    resp.imageVersionIds.add(cv.Id);
                    resp.requiresMultimodal = true;
                } else if (ext == 'pdf') {
                    resp.pdfVersionIds.add(cv.Id);
                    resp.requiresMultimodal = true;
                } else {
                    resp.unsupported.add(cv.Title + '.' + ext);
                }
            }
            out.add(resp);
        }
        return out;
    }
}
