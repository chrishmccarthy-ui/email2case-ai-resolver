/**
 * CsvChunkedReader
 * --------------------------------------------------------------------
 * Reads large CSV attachments via Range-header callouts to the org's
 * own REST API, filters rows matching a regex, accumulates matches
 * across chained Queueable invocations, then writes the filtered
 * payload to the Case for downstream prompt processing.
 *
 * Use for CSV/log files > 5MB. Smaller files should be passed inline
 * via EmailTextAttachmentResource.
 */
public with sharing class CsvChunkedReader
        implements Queueable, Database.AllowsCallouts {

    private static final Integer CHUNK_BYTES  = 1024 * 1024;            // 1 MB
    private static final Integer MAX_MATCHES  = 200;
    private static final String  FILTER_REGEX = '(?i)REJECTED|FAILED|ERROR';

    private Id     cvId;
    private Id     caseId;
    private Integer offset;
    private Integer totalSize;
    private String  headerRow;
    private String  carryover;
    private List<String> matches;

    public CsvChunkedReader(Id cvId, Id caseId) {
        this(cvId, caseId, 0, null, null, '', new List<String>());
    }

    private CsvChunkedReader(Id cvId, Id caseId, Integer offset,
                              Integer total, String header,
                              String carry, List<String> matches) {
        this.cvId = cvId;
        this.caseId = caseId;
        this.offset = offset;
        this.totalSize = total;
        this.headerRow = header;
        this.carryover = carry;
        this.matches = matches;
    }

    public void execute(QueueableContext ctx) {
        try {
            if (totalSize == null) {
                totalSize = [SELECT ContentSize FROM ContentVersion WHERE Id = :cvId].ContentSize;
            }

            Integer endByte = Math.min(offset + CHUNK_BYTES - 1, totalSize - 1);

            HttpRequest req = new HttpRequest();
            req.setEndpoint('callout:SelfOrg/services/data/v62.0/sobjects/ContentVersion/'
                            + cvId + '/VersionData');
            req.setMethod('GET');
            req.setHeader('Range', 'bytes=' + offset + '-' + endByte);
            req.setTimeout(60000);

            HttpResponse res = new Http().send(req);
            Integer status = res.getStatusCode();
            if (status != 206 && status != 200) {
                failWith('Chunk fetch HTTP ' + status + ' at offset ' + offset +
                         '. Body: ' + res.getBody().left(500));
                return;
            }

            String text = carryover + res.getBody();
            List<String> lines = text.split('\n');

            String newCarry = '';
            Boolean atEof = (endByte >= totalSize - 1);
            if (!atEof && !lines.isEmpty()) {
                newCarry = lines.remove(lines.size() - 1);
            }

            if (offset == 0 && headerRow == null && !lines.isEmpty()) {
                headerRow = lines.remove(0);
            }

            Pattern p = Pattern.compile(FILTER_REGEX);
            for (String line : lines) {
                if (matches.size() >= MAX_MATCHES) break;
                if (p.matcher(line).find()) matches.add(line);
            }

            Boolean done = atEof || matches.size() >= MAX_MATCHES;

            if (done) {
                String header = headerRow == null ? '' : headerRow;
                String payload = header + '\n' + String.join(matches, '\n');
                update new Case(
                    Id = caseId,
                    AI_Filtered_CSV__c    = payload.left(131000),
                    AI_CSV_Match_Count__c = matches.size(),
                    AI_CSV_Status__c      = 'Complete'
                );
            } else {
                System.enqueueJob(new CsvChunkedReader(
                    cvId, caseId, endByte + 1, totalSize, headerRow, newCarry, matches
                ));
            }
        } catch (Exception e) {
            failWith('Queueable error: ' + e.getMessage());
        }
    }

    private void failWith(String msg) {
        update new Case(
            Id = caseId,
            AI_CSV_Status__c = 'Error',
            AI_CSV_Error__c  = msg.left(32000)
        );
    }
}
