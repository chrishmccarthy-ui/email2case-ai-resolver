@IsTest
private class MultimodalParseQueueableTest {

    private class MockSuccess implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(JSON.serialize(new Map<String, Object>{
                'content' => new List<Object>{
                    new Map<String, Object>{
                        'type' => 'text',
                        'text' => '{"tableCount": 3, "hasIpsSwitchTable": true, ' +
                                  '"hasActcLeg4Table": false, "summary": "Test"}'
                    }
                }
            }));
            return res;
        }
    }

    private class MockError implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(529);
            res.setBody('{"error": "overloaded"}');
            return res;
        }
    }

    @IsTest
    static void successfulCalloutWritesResultToCase() {
        Case c = new Case(Subject = 'Test', Status = 'New');
        insert c;

        Test.setMock(HttpCalloutMock.class, new MockSuccess());
        Test.startTest();
        System.enqueueJob(new MultimodalParseQueueable(
            c.Id, null, new List<Id>(), new List<Id>(),
            '<table>html body</table>', 'supplemental text'
        ));
        Test.stopTest();

        Case updated = [SELECT AI_Parse_Status__c, AI_Parse_Result__c FROM Case WHERE Id = :c.Id];
        System.assertEquals('Complete', updated.AI_Parse_Status__c);
        System.assert(updated.AI_Parse_Result__c.contains('tableCount'));
    }

    @IsTest
    static void errorResponseRecordedOnCase() {
        Case c = new Case(Subject = 'Test', Status = 'New');
        insert c;

        Test.setMock(HttpCalloutMock.class, new MockError());
        Test.startTest();
        System.enqueueJob(new MultimodalParseQueueable(
            c.Id, null, new List<Id>(), new List<Id>(), '', ''
        ));
        Test.stopTest();

        Case updated = [SELECT AI_Parse_Status__c, AI_Parse_Error__c FROM Case WHERE Id = :c.Id];
        System.assertEquals('Error', updated.AI_Parse_Status__c);
        System.assert(updated.AI_Parse_Error__c.contains('529'));
    }

    @IsTest
    static void enqueueWrapperStampsPending() {
        Case c = new Case(Subject = 'Test', Status = 'New');
        insert c;

        Test.setMock(HttpCalloutMock.class, new MockSuccess());

        EnqueueMultimodalParse.Request req = new EnqueueMultimodalParse.Request();
        req.caseId = c.Id;
        req.emailMessageId = null;
        req.imageVersionIds = new List<Id>();
        req.pdfVersionIds = new List<Id>();
        req.htmlBody = '<p>body</p>';
        req.supplementalText = '';

        Test.startTest();
        EnqueueMultimodalParse.run(new List<EnqueueMultimodalParse.Request>{req});
        Test.stopTest();

        // After test stop, the queueable has executed against the mock
        Case updated = [SELECT AI_Parse_Status__c FROM Case WHERE Id = :c.Id];
        System.assertEquals('Complete', updated.AI_Parse_Status__c);
    }

    @IsTest
    static void completeMilestoneIsBulkSafe() {
        Case c1 = new Case(Subject = 'Test 1', Status = 'New');
        Case c2 = new Case(Subject = 'Test 2', Status = 'New');
        insert new List<Case>{c1, c2};

        // No actual milestones in test data — verify no exception
        CompleteCaseMilestone.Request r1 = new CompleteCaseMilestone.Request();
        r1.caseId = c1.Id;
        CompleteCaseMilestone.Request r2 = new CompleteCaseMilestone.Request();
        r2.caseId = c2.Id;

        Test.startTest();
        CompleteCaseMilestone.complete(new List<CompleteCaseMilestone.Request>{r1, r2});
        Test.stopTest();
    }
}
