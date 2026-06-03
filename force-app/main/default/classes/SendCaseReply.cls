/**
 * SendCaseReply
 * --------------------------------------------------------------------
 * Sends an outbound reply email via Messaging.SingleEmailMessage,
 * threaded to the original incoming EmailMessage. Salesforce
 * automatically logs it as an EmailMessage on the Case when
 * setSaveAsActivity(true) + setWhatId(caseId) are set.
 *
 * If an OrgWideEmailAddress is configured (parameter
 * orgWideEmailAddressName), it's used as the From. Otherwise the
 * sending user's address is used.
 *
 * Also stamps Case.AI_Auto_Resolved__c = true on success.
 */
public with sharing class SendCaseReply {

    public class Request {
        @InvocableVariable(required=true) public Id caseId;
        @InvocableVariable(required=true) public String toAddress;
        @InvocableVariable(required=true) public String subject;
        @InvocableVariable(required=true) public String htmlBody;
        @InvocableVariable public Id replyToEmailMessageId;
        @InvocableVariable public String orgWideEmailAddressName;
    }

    public class Response {
        @InvocableVariable public Boolean success;
        @InvocableVariable public String errorMessage;
    }

    @InvocableMethod(
        label='Send Case Reply'
        description='Sends an outbound email reply threaded to the Case and stamps auto-resolved'
        callout=false
        category='Email-to-Case AI'
    )
    public static List<Response> send(List<Request> requests) {
        List<Response> responses = new List<Response>();

        // Resolve OWA addresses if requested
        Set<String> owaNames = new Set<String>();
        for (Request r : requests) {
            if (String.isNotBlank(r.orgWideEmailAddressName)) {
                owaNames.add(r.orgWideEmailAddressName);
            }
        }
        Map<String, Id> owaByName = new Map<String, Id>();
        if (!owaNames.isEmpty()) {
            for (OrgWideEmailAddress owa : [
                SELECT Id, DisplayName FROM OrgWideEmailAddress WHERE DisplayName IN :owaNames
            ]) {
                owaByName.put(owa.DisplayName, owa.Id);
            }
        }

        // Look up MessageIdentifier on the original email for threading headers
        Set<Id> emailIds = new Set<Id>();
        for (Request r : requests) {
            if (r.replyToEmailMessageId != null) emailIds.add(r.replyToEmailMessageId);
        }
        Map<Id, EmailMessage> origMessages = new Map<Id, EmailMessage>();
        if (!emailIds.isEmpty()) {
            origMessages = new Map<Id, EmailMessage>([
                SELECT Id, MessageIdentifier, Headers
                FROM EmailMessage WHERE Id IN :emailIds
            ]);
        }

        List<Messaging.SingleEmailMessage> outbound = new List<Messaging.SingleEmailMessage>();
        List<Request> aligned = new List<Request>();

        for (Request r : requests) {
            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setToAddresses(new String[]{r.toAddress});
            email.setSubject(r.subject);
            email.setHtmlBody(r.htmlBody);
            email.setWhatId(r.caseId);
            email.setSaveAsActivity(true);
            email.setTreatTargetObjectAsRecipient(false);
            email.setTreatBodiesAsTemplate(false);

            Id owaId = owaByName.get(r.orgWideEmailAddressName);
            if (owaId != null) email.setOrgWideEmailAddressId(owaId);

            // Threading: set In-Reply-To and References headers so client mail
            // apps render the conversation as a continuation
            EmailMessage orig = origMessages.get(r.replyToEmailMessageId);
            if (orig != null && String.isNotBlank(orig.MessageIdentifier)) {
                email.setInReplyTo(orig.MessageIdentifier);
                email.setReferences(orig.MessageIdentifier);
            }

            outbound.add(email);
            aligned.add(r);
        }

        // Send + capture per-message result
        Messaging.SendEmailResult[] sendResults;
        try {
            sendResults = Messaging.sendEmail(outbound, false); // allOrNone=false
        } catch (Exception ex) {
            // Catastrophic failure — return error for every request
            for (Integer i = 0; i < requests.size(); i++) {
                Response resp = new Response();
                resp.success = false;
                resp.errorMessage = 'sendEmail threw: ' + ex.getMessage();
                responses.add(resp);
            }
            return responses;
        }

        List<Case> caseUpdates = new List<Case>();
        for (Integer i = 0; i < sendResults.size(); i++) {
            Response resp = new Response();
            if (sendResults[i].isSuccess()) {
                resp.success = true;
                caseUpdates.add(new Case(
                    Id = aligned[i].caseId,
                    AI_Auto_Resolved__c = true,
                    Status = 'Closed'
                ));
            } else {
                resp.success = false;
                List<String> errs = new List<String>();
                for (Messaging.SendEmailError e : sendResults[i].getErrors()) {
                    errs.add(e.getStatusCode() + ': ' + e.getMessage());
                }
                resp.errorMessage = String.join(errs, ' | ');
            }
            responses.add(resp);
        }
        if (!caseUpdates.isEmpty()) update caseUpdates;
        return responses;
    }
}
