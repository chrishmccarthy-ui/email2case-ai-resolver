/**
 * EnqueueMultimodalParse
 * --------------------------------------------------------------------
 * Invocable wrapper that lets Flow kick off the multimodal Queueable.
 */
public with sharing class EnqueueMultimodalParse {

    public class Request {
        @InvocableVariable(required=true) public Id caseId;
        @InvocableVariable(required=true) public Id emailMessageId;
        @InvocableVariable public List<Id> imageVersionIds;
        @InvocableVariable public List<Id> pdfVersionIds;
        @InvocableVariable public String htmlBody;
        @InvocableVariable public String supplementalText;
    }

    @InvocableMethod(
        label='Enqueue Multimodal Email Parse'
        description='Enqueues the async multimodal parse job and sets AI_Parse_Status to Pending'
        callout=false
        category='Email-to-Case AI'
    )
    public static void run(List<Request> requests) {
        List<Case> toUpdate = new List<Case>();
        for (Request r : requests) {
            System.enqueueJob(new MultimodalParseQueueable(
                r.caseId, r.emailMessageId,
                r.imageVersionIds, r.pdfVersionIds,
                r.htmlBody, r.supplementalText
            ));
            toUpdate.add(new Case(Id = r.caseId, AI_Parse_Status__c = 'Pending'));
        }
        if (!toUpdate.isEmpty()) update toUpdate;
    }
}
