/**
 * AiDraftReviewerController
 * --------------------------------------------------------------------
 * @AuraEnabled controller for the emailToCaseAiDraftReviewer LWC.
 * Returns aggregated case + email + KB + draft data, and exposes
 * imperative send / regenerate actions.
 */
public with sharing class AiDraftReviewerController {

    public class DraftData {
        @AuraEnabled public String  caseNumber;
        @AuraEnabled public String  accountName;
        @AuraEnabled public String  aiSummary;
        @AuraEnabled public String  issueCategory;
        @AuraEnabled public Decimal confidence;
        @AuraEnabled public Integer rejectedTxnCount;
        @AuraEnabled public String  knowledgeTitle;
        @AuraEnabled public Id      knowledgeArticleVersionId;
        @AuraEnabled public String  originalEmailSubject;
        @AuraEnabled public String  originalEmailFrom;
        @AuraEnabled public Id      originalEmailId;
        @AuraEnabled public String  originalEmailSnippet;
        @AuraEnabled public String  draftBody;
        @AuraEnabled public String  replyToAddress;
        @AuraEnabled public String  replySubject;
    }

    @AuraEnabled(cacheable=true)
    public static DraftData getDraftData(Id caseId) {
        DraftData d = new DraftData();

        Case c = [
            SELECT CaseNumber, Account.Name,
                   AI_Summary__c, AI_Issue_Category__c, AI_Rejected_Txn_Count__c,
                   AI_Parse_Result__c
            FROM Case WHERE Id = :caseId
        ];
        d.caseNumber       = c.CaseNumber;
        d.accountName      = c.Account != null ? c.Account.Name : null;
        d.aiSummary        = c.AI_Summary__c;
        d.issueCategory    = c.AI_Issue_Category__c;
        d.rejectedTxnCount = c.AI_Rejected_Txn_Count__c != null ? c.AI_Rejected_Txn_Count__c.intValue() : null;

        // Confidence lives inside AI_Parse_Result__c JSON
        if (String.isNotBlank(c.AI_Parse_Result__c)) {
            try {
                Map<String, Object> m = (Map<String, Object>)
                    JSON.deserializeUntyped(c.AI_Parse_Result__c.replaceAll('(?s)```json|```',''));
                Object conf = m.get('confidence');
                if (conf instanceof Decimal) d.confidence = (Decimal) conf;
                else if (conf instanceof Double) d.confidence = Decimal.valueOf((Double) conf);
                else if (conf instanceof Integer) d.confidence = Decimal.valueOf((Integer) conf);
            } catch (Exception ignored) {}
        }

        // Most recent incoming email on the Case
        List<EmailMessage> emails = [
            SELECT Id, Subject, FromAddress, TextBody
            FROM EmailMessage
            WHERE ParentId = :caseId AND Incoming = true
            ORDER BY MessageDate DESC NULLS LAST
            LIMIT 1
        ];
        if (!emails.isEmpty()) {
            EmailMessage em = emails[0];
            d.originalEmailId      = em.Id;
            d.originalEmailSubject = em.Subject;
            d.originalEmailFrom    = em.FromAddress;
            d.replyToAddress       = em.FromAddress;
            d.replySubject         = em.Subject != null && em.Subject.startsWith('Re:')
                                     ? em.Subject : 'Re: ' + em.Subject;
            d.originalEmailSnippet = em.TextBody != null
                                     ? em.TextBody.left(500)
                                     : null;
        }

        // Attached KB article
        List<CaseArticle> arts = [
            SELECT KnowledgeArticleId
            FROM CaseArticle WHERE CaseId = :caseId
            ORDER BY CreatedDate DESC LIMIT 1
        ];
        if (!arts.isEmpty()) {
            // Find the latest published version
            List<Knowledge__kav> kavs = [
                SELECT Id, Title FROM Knowledge__kav
                WHERE KnowledgeArticleId = :arts[0].KnowledgeArticleId
                  AND PublishStatus = 'Online'
                ORDER BY LastPublishedDate DESC LIMIT 1
            ];
            if (!kavs.isEmpty()) {
                d.knowledgeArticleVersionId = kavs[0].Id;
                d.knowledgeTitle = kavs[0].Title;
            }
        }

        // Draft body — pull from a transient store on the Case if pre-generated
        // by Stage 2, or empty (LWC regenerates via the prompt template)
        d.draftBody = '';
        return d;
    }

    /**
     * Invokes the Draft_Customer_Reply prompt template programmatically.
     * Requires:
     *   - A Knowledge article attached to the Case (Stage 2 attaches it
     *     automatically; if a rep opened this LWC before Stage 2 ran, this
     *     will throw with a clear message).
     *   - At least one incoming EmailMessage on the Case.
     *
     * Uses ConnectApi.EinsteinLLM.generateMessagesForPromptTemplate, which
     * has been stable since Spring '24. If your org needs a different API
     * (some orgs use ConnectApi.EinsteinLLM.generateMessage with a
     * GenerateMessageInput shape), swap the body below — the inputs we
     * resolve are the same either way.
     */
    @AuraEnabled
    public static String generateDraft(Id caseId) {
        // Verify the Case has an attached published Knowledge article
        List<CaseArticle> arts = [
            SELECT KnowledgeArticleId
            FROM CaseArticle
            WHERE CaseId = :caseId
            ORDER BY CreatedDate DESC LIMIT 1
        ];
        if (arts.isEmpty()) {
            throw new AuraHandledException(
                'No Knowledge article is attached to this Case. ' +
                'Wait for Stage 2 to run, or attach an article manually.');
        }
        List<Knowledge__kav> kavs = [
            SELECT Id FROM Knowledge__kav
            WHERE KnowledgeArticleId = :arts[0].KnowledgeArticleId
              AND PublishStatus = 'Online'
            ORDER BY LastPublishedDate DESC LIMIT 1
        ];
        if (kavs.isEmpty()) {
            throw new AuraHandledException(
                'Attached article has no published version.');
        }

        // Find the most recent incoming email
        List<EmailMessage> emails = [
            SELECT Id FROM EmailMessage
            WHERE ParentId = :caseId AND Incoming = true
            ORDER BY MessageDate DESC NULLS LAST LIMIT 1
        ];
        if (emails.isEmpty()) {
            throw new AuraHandledException('No incoming email on this Case.');
        }

        // Build the ConnectApi input
        try {
            ConnectApi.EinsteinPromptTemplateGenerationsInput input =
                new ConnectApi.EinsteinPromptTemplateGenerationsInput();
            input.isPreview = false;
            input.additionalConfig = new ConnectApi.EinsteinLlmAdditionalConfigInput();
            input.additionalConfig.applicationName = 'AiDraftReviewer';
            input.inputParams = new Map<String, ConnectApi.WrappedValue>();

            ConnectApi.WrappedValue caseWrap = new ConnectApi.WrappedValue();
            caseWrap.value = new Map<String, Object>{ 'id' => caseId };
            input.inputParams.put('Input:Case', caseWrap);

            ConnectApi.WrappedValue artWrap = new ConnectApi.WrappedValue();
            artWrap.value = new Map<String, Object>{ 'id' => kavs[0].Id };
            input.inputParams.put('Input:Article', artWrap);

            ConnectApi.WrappedValue emWrap = new ConnectApi.WrappedValue();
            emWrap.value = new Map<String, Object>{ 'id' => emails[0].Id };
            input.inputParams.put('Input:EmailMsg', emWrap);

            ConnectApi.EinsteinPromptTemplateGenerationsRepresentation result =
                ConnectApi.EinsteinLLM.generateMessagesForPromptTemplate(
                    'Draft_Customer_Reply', input);

            if (result == null || result.generations == null || result.generations.isEmpty()) {
                throw new AuraHandledException('Prompt template returned no generations.');
            }
            return result.generations[0].text;
        } catch (AuraHandledException reraise) {
            throw reraise;
        } catch (Exception ex) {
            throw new AuraHandledException(
                'Prompt generation failed: ' + ex.getMessage());
        }
    }

    @AuraEnabled
    public static String sendReply(Id caseId, String toAddress, String subject,
                                    String htmlBody, Id replyToEmailMessageId) {
        SendCaseReply.Request r = new SendCaseReply.Request();
        r.caseId = caseId;
        r.toAddress = toAddress;
        r.subject = subject;
        r.htmlBody = htmlBody;
        r.replyToEmailMessageId = replyToEmailMessageId;

        List<SendCaseReply.Response> results =
            SendCaseReply.send(new List<SendCaseReply.Request>{r});

        if (results[0].success) {
            // Complete milestone in the same transaction
            CompleteCaseMilestone.Request mr = new CompleteCaseMilestone.Request();
            mr.caseId = caseId;
            CompleteCaseMilestone.complete(new List<CompleteCaseMilestone.Request>{mr});
            return 'sent';
        }
        throw new AuraHandledException(results[0].errorMessage);
    }
}
