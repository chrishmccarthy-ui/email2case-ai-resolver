/**
 * MultimodalParseQueueable
 * --------------------------------------------------------------------
 * Async path for emails with image/PDF attachments. Constructs a
 * multimodal Anthropic Messages API request, posts via the Anthropic
 * Named Credential, and writes the result back to the Case for a
 * downstream record-triggered flow to pick up.
 */
public with sharing class MultimodalParseQueueable
        implements Queueable, Database.AllowsCallouts {

    private Id caseId;
    private Id emailMessageId;
    private List<Id> imageVersionIds;
    private List<Id> pdfVersionIds;
    private String htmlBody;
    private String supplementalText;

    public MultimodalParseQueueable(Id caseId, Id emailId,
                                     List<Id> images, List<Id> pdfs,
                                     String html, String text) {
        this.caseId = caseId;
        this.emailMessageId = emailId;
        this.imageVersionIds = images == null ? new List<Id>() : images;
        this.pdfVersionIds   = pdfs   == null ? new List<Id>() : pdfs;
        this.htmlBody = html == null ? '' : html;
        this.supplementalText = text == null ? '' : text;
    }

    public void execute(QueueableContext ctx) {
        try {
            Set<Id> all = new Set<Id>();
            all.addAll(imageVersionIds);
            all.addAll(pdfVersionIds);

            Map<Id, ContentVersion> files = new Map<Id, ContentVersion>();
            if (!all.isEmpty()) {
                for (ContentVersion cv : [
                    SELECT Id, Title, FileExtension, ContentSize, VersionData
                    FROM ContentVersion
                    WHERE Id IN :all
                ]) {
                    files.put(cv.Id, cv);
                }
            }

            List<Object> contentBlocks = new List<Object>();

            for (ContentVersion cv : files.values()) {
                String ext = (cv.FileExtension == null ? '' : cv.FileExtension).toLowerCase();
                String blockType, mediaType;

                if (ext == 'pdf' && cv.ContentSize <= 32 * 1024 * 1024) {
                    blockType = 'document';
                    mediaType = 'application/pdf';
                } else if (cv.ContentSize <= 5 * 1024 * 1024 &&
                           (ext == 'png' || ext == 'jpg' || ext == 'jpeg' || ext == 'webp')) {
                    blockType = 'image';
                    mediaType = 'image/' + (ext == 'jpg' ? 'jpeg' : ext);
                } else {
                    continue;
                }

                contentBlocks.add(new Map<String, Object>{
                    'type'   => blockType,
                    'source' => new Map<String, Object>{
                        'type'       => 'base64',
                        'media_type' => mediaType,
                        'data'       => EncodingUtil.base64Encode(cv.VersionData)
                    }
                });
            }

            // Final text block with instructions + body + supplemental
            contentBlocks.add(new Map<String, Object>{
                'type' => 'text',
                'text' => buildPrompt()
            });

            HttpRequest req = new HttpRequest();
            req.setEndpoint('callout:Anthropic/v1/messages');
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/json');
            req.setHeader('anthropic-version', '2023-06-01');
            req.setTimeout(120000);
            req.setBody(JSON.serialize(new Map<String, Object>{
                'model'      => 'claude-sonnet-4-5',
                'max_tokens' => 2000,
                'messages'   => new List<Object>{
                    new Map<String, Object>{
                        'role'    => 'user',
                        'content' => contentBlocks
                    }
                }
            }));

            HttpResponse res = new Http().send(req);

            Case c = new Case(Id = caseId);
            if (res.getStatusCode() == 200) {
                c.AI_Parse_Result__c = extractAssistantText(res.getBody()).left(131000);
                c.AI_Parse_Status__c = 'Complete';
            } else {
                c.AI_Parse_Status__c = 'Error';
                c.AI_Parse_Error__c  =
                    ('HTTP ' + res.getStatusCode() + ': ' + res.getBody()).left(32000);
            }
            update c;
        } catch (Exception e) {
            update new Case(
                Id = caseId,
                AI_Parse_Status__c = 'Error',
                AI_Parse_Error__c  = ('Queueable error: ' + e.getMessage() +
                                      ' @ ' + e.getStackTraceString()).left(32000)
            );
        }
    }

    private String buildPrompt() {
        return 'You are parsing a transaction alert email. Tables may appear ' +
               'in the HTML body, in attached images, or in attached PDFs. ' +
               'Treat all sources equivalently when counting tables and ' +
               'detecting IPS SWITCH / ACTC / LEG4 content.\n\n' +
               'Return ONLY the JSON object below. No markdown fences, no commentary.\n' +
               '{ "tableCount": <int>, "hasIpsSwitchTable": <bool>, ' +
               '"hasActcLeg4Table": <bool>, ' +
               '"tableSources": {"html": <int>, "images": <int>, "pdfs": <int>}, ' +
               '"timestamp": "<HH:MM:SS or null>", ' +
               '"windowStart": "<HH:MM:SS or null>", ' +
               '"windowEnd": "<HH:MM:SS or null>", ' +
               '"rejectedTxnCount": <int or null>, ' +
               '"primaryIssueCategory": "<IPS_SWITCH | ACTC_LEG4 | BOTH | OTHER>", ' +
               '"summary": "<one sentence>", ' +
               '"confidence": <0.0-1.0>, ' +
               '"attachmentDerivedFindings": "<sentence or null>" }\n\n' +
               'HTML body:\n' + htmlBody + '\n\n' +
               (String.isBlank(supplementalText)
                   ? ''
                   : 'Text attachments:\n' + supplementalText);
    }

    private String extractAssistantText(String body) {
        Map<String, Object> p = (Map<String, Object>) JSON.deserializeUntyped(body);
        Object contentObj = p.get('content');
        if (!(contentObj instanceof List<Object>)) return '';
        for (Object block : (List<Object>) contentObj) {
            Map<String, Object> b = (Map<String, Object>) block;
            if (b.get('type') == 'text') return (String) b.get('text');
        }
        return '';
    }
}
