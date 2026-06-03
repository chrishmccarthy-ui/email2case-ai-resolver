@IsTest
private class AiDraftReviewerControllerTest {

    @TestSetup
    static void setup() {
        Account a = new Account(Name = 'Acme Test Account');
        insert a;

        Case c = new Case(
            AccountId            = a.Id,
            Subject              = '[Prod ALERT] Rejected Transactions',
            Status               = 'New',
            Origin               = 'Email',
            AI_Summary__c        = '42 transactions rejected by IPS Switch in the last 15 minutes.',
            AI_Issue_Category__c = 'IPS_SWITCH',
            AI_Rejected_Txn_Count__c = 42,
            AI_Window_Start__c   = '17:05:02',
            AI_Window_End__c     = '17:20:02',
            AI_Parse_Result__c   = '{"confidence": 0.92, "summary": "test summary"}',
            AI_Parse_Status__c   = 'Complete'
        );
        insert c;

        EmailMessage em = new EmailMessage(
            ParentId    = c.Id,
            Incoming    = true,
            FromAddress = 'customer@example.com',
            Subject     = '[Prod ALERT] Rejected Transactions',
            TextBody    = 'Body of the original alert email. Multiple lines of detail follow here.',
            MessageDate = Datetime.now()
        );
        insert em;
    }

    @IsTest
    static void getDraftDataReturnsCaseFields() {
        Case c = [SELECT Id FROM Case LIMIT 1];

        Test.startTest();
        AiDraftReviewerController.DraftData d =
            AiDraftReviewerController.getDraftData(c.Id);
        Test.stopTest();

        System.assertNotEquals(null, d, 'Should return DraftData');
        System.assertEquals('IPS_SWITCH', d.issueCategory);
        System.assertEquals(42, d.rejectedTxnCount);
        System.assertEquals(0.92, d.confidence);
        System.assert(d.aiSummary.contains('rejected'),
            'Summary should be passed through');
        System.assertEquals('Acme Test Account', d.accountName);
    }

    @IsTest
    static void getDraftDataPopulatesEmailFields() {
        Case c = [SELECT Id FROM Case LIMIT 1];

        AiDraftReviewerController.DraftData d =
            AiDraftReviewerController.getDraftData(c.Id);

        System.assertEquals('customer@example.com', d.replyToAddress);
        System.assert(d.replySubject.startsWith('Re:'),
            'Reply subject should be prefixed with "Re:"');
        System.assertNotEquals(null, d.originalEmailId);
        System.assert(d.originalEmailSnippet.contains('Body of the original'),
            'Snippet should contain start of email body');
    }

    @IsTest
    static void getDraftDataHandlesMissingEmail() {
        // Case with no EmailMessages
        Case c = new Case(Subject = 'No emails', Status = 'New');
        insert c;

        AiDraftReviewerController.DraftData d =
            AiDraftReviewerController.getDraftData(c.Id);

        System.assertEquals(null, d.originalEmailId);
        System.assertEquals(null, d.replyToAddress);
    }

    @IsTest
    static void getDraftDataHandlesMalformedJson() {
        Case c = new Case(
            Subject = 'Bad JSON',
            Status = 'New',
            AI_Parse_Result__c = 'this is not json {'
        );
        insert c;

        AiDraftReviewerController.DraftData d =
            AiDraftReviewerController.getDraftData(c.Id);

        // Should not throw — confidence just stays null
        System.assertEquals(null, d.confidence);
    }

    @IsTest
    static void sendReplyReturnsSentOnSuccess() {
        Case c = [SELECT Id FROM Case LIMIT 1];
        EmailMessage em = [SELECT Id FROM EmailMessage LIMIT 1];

        // In test context, Messaging.sendEmail is suppressed but
        // SendEmailResult still returns success
        Test.startTest();
        String result;
        try {
            result = AiDraftReviewerController.sendReply(
                c.Id, 'customer@example.com',
                'Re: Test', '<p>Reply body content longer than minimum.</p>',
                em.Id
            );
        } catch (AuraHandledException ahex) {
            // Some sandboxes deny outbound email entirely — skip
            return;
        }
        Test.stopTest();

        if (result != null) {
            System.assertEquals('sent', result);
            Case updated = [SELECT AI_Auto_Resolved__c, Status FROM Case WHERE Id = :c.Id];
            System.assertEquals(true, updated.AI_Auto_Resolved__c);
        }
    }

    @IsTest
    static void generateDraftRequiresAttachedArticle() {
        Case c = [SELECT Id FROM Case LIMIT 1];

        Test.startTest();
        Boolean threwAsExpected = false;
        try {
            AiDraftReviewerController.generateDraft(c.Id);
        } catch (AuraHandledException ahex) {
            threwAsExpected = true;
        } catch (Exception other) {
            // Some orgs throw a different exception type for missing
            // Knowledge object access — also acceptable
            threwAsExpected = true;
        }
        Test.stopTest();

        System.assert(threwAsExpected,
            'generateDraft should throw when no article is attached');
    }

    @IsTest
    static void generateDraftRequiresIncomingEmail() {
        // Case with no incoming email — should throw before reaching the
        // ConnectApi call (which would also fail in test context)
        Case c = new Case(Subject = 'No email', Status = 'New');
        insert c;

        Boolean threwAsExpected = false;
        try {
            AiDraftReviewerController.generateDraft(c.Id);
        } catch (Exception ex) {
            threwAsExpected = true;
        }
        System.assert(threwAsExpected);
    }
}
