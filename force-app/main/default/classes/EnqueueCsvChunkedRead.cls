/**
 * EnqueueCsvChunkedRead
 * --------------------------------------------------------------------
 * Invocable wrapper for Flow. Kicks off CsvChunkedReader and stamps
 * the Case to Pending.
 */
public with sharing class EnqueueCsvChunkedRead {

    public class Request {
        @InvocableVariable(required=true) public Id caseId;
        @InvocableVariable(required=true) public Id contentVersionId;
    }

    @InvocableMethod(
        label='Enqueue CSV Chunked Read'
        description='Starts streaming a large CSV in 1MB chunks via chained Queueables'
        callout=false
        category='Email-to-Case AI'
    )
    public static void run(List<Request> requests) {
        List<Case> toUpdate = new List<Case>();
        for (Request r : requests) {
            System.enqueueJob(new CsvChunkedReader(r.contentVersionId, r.caseId));
            toUpdate.add(new Case(Id = r.caseId, AI_CSV_Status__c = 'Pending'));
        }
        if (!toUpdate.isEmpty()) update toUpdate;
    }
}
