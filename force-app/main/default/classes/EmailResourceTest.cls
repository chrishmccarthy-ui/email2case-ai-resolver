@IsTest
private class EmailResourceTest {

    /**
     * Builds a Case + EmailMessage + the requested mix of file attachments.
     * Returns the EmailMessage Id.
     */
    private static Id buildFixture(Map<String, Blob> filesByName) {
        Case c = new Case(Subject = 'Fixture', Status = 'New', Origin = 'Email');
        insert c;

        EmailMessage em = new EmailMessage(
            ParentId = c.Id,
            Incoming = true,
            Subject = '[ Prod - ALERT - XSP ] REJECTED TRANSACTIONS REPORT - 11-12-2025 17:20:02 PST',
            FromAddress = 'alerts@example.com',
            HtmlBody = '<table><th>TRANSACTIONS REJECTED IN LAST 15 MINUTE</th><tr><td>42</td></tr></table>'
        );
        insert em;

        List<ContentVersion> versions = new List<ContentVersion>();
        for (String name : filesByName.keySet()) {
            ContentVersion cv = new ContentVersion(
                Title = name.substringBeforeLast('.'),
                PathOnClient = name,
                VersionData = filesByName.get(name),
                IsMajorVersion = true
            );
            versions.add(cv);
        }
        insert versions;

        // Re-query to get ContentDocumentId
        Map<Id, Id> versionToDoc = new Map<Id, Id>();
        for (ContentVersion cv : [
            SELECT Id, ContentDocumentId FROM ContentVersion WHERE Id IN :versions
        ]) {
            versionToDoc.put(cv.Id, cv.ContentDocumentId);
        }

        List<ContentDocumentLink> links = new List<ContentDocumentLink>();
        for (Id docId : versionToDoc.values()) {
            links.add(new ContentDocumentLink(
                ContentDocumentId = docId,
                LinkedEntityId    = em.Id,
                ShareType         = 'V'
            ));
        }
        insert links;
        return em.Id;
    }

    @IsTest
    static void imageResourceReturnsMarkers() {
        Id emId = buildFixture(new Map<String, Blob>{
            'screenshot.png' => Blob.valueOf('fake png bytes')
        });

        EmailImageResource.Request req = new EmailImageResource.Request();
        req.emailMessageId = emId;

        Test.startTest();
        List<EmailImageResource.Response> resp =
            EmailImageResource.resolve(new List<EmailImageResource.Request>{req});
        Test.stopTest();

        System.assert(resp[0].prompt.contains('{!Image:'));
        System.assert(resp[0].prompt.contains('mediaType=image/png'));
    }

    @IsTest
    static void imageResourceHandlesNoAttachments() {
        Id emId = buildFixture(new Map<String, Blob>{});

        EmailImageResource.Request req = new EmailImageResource.Request();
        req.emailMessageId = emId;
        List<EmailImageResource.Response> resp =
            EmailImageResource.resolve(new List<EmailImageResource.Request>{req});

        System.assertEquals('[no image attachments]', resp[0].prompt);
    }

    @IsTest
    static void pdfResourceReturnsMarkers() {
        Id emId = buildFixture(new Map<String, Blob>{
            'report.pdf' => Blob.valueOf('fake pdf')
        });

        EmailPdfResource.Request req = new EmailPdfResource.Request();
        req.emailMessageId = emId;

        List<EmailPdfResource.Response> resp =
            EmailPdfResource.resolve(new List<EmailPdfResource.Request>{req});

        System.assert(resp[0].prompt.contains('{!Document:'));
        System.assert(resp[0].prompt.contains('application/pdf'));
    }

    @IsTest
    static void textResourceConcatenates() {
        Id emId = buildFixture(new Map<String, Blob>{
            'log.csv' => Blob.valueOf('row1\nrow2,REJECTED\nrow3')
        });

        EmailTextAttachmentResource.Request req = new EmailTextAttachmentResource.Request();
        req.emailMessageId = emId;
        List<EmailTextAttachmentResource.Response> resp =
            EmailTextAttachmentResource.resolve(new List<EmailTextAttachmentResource.Request>{req});

        System.assert(resp[0].prompt.contains('REJECTED'));
        System.assert(resp[0].prompt.contains('log.csv'));
    }

    @IsTest
    static void extractorRoutesByType() {
        Id emId = buildFixture(new Map<String, Blob>{
            'screenshot.png' => Blob.valueOf('img'),
            'report.pdf'     => Blob.valueOf('pdf'),
            'log.csv'        => Blob.valueOf('a,b,c\nx,REJECTED,z')
        });

        EmailAttachmentExtractor.Request req = new EmailAttachmentExtractor.Request();
        req.emailMessageId = emId;

        Test.startTest();
        List<EmailAttachmentExtractor.Response> resp =
            EmailAttachmentExtractor.extract(new List<EmailAttachmentExtractor.Request>{req});
        Test.stopTest();

        EmailAttachmentExtractor.Response r = resp[0];
        System.assertEquals(3, r.attachmentCount);
        System.assertEquals(1, r.imageVersionIds.size());
        System.assertEquals(1, r.pdfVersionIds.size());
        System.assert(r.requiresMultimodal);
        System.assert(r.extractedText.contains('REJECTED'));
    }

    @IsTest
    static void mirrorMovesAttachmentsToCase() {
        Id emId = buildFixture(new Map<String, Blob>{
            'foo.png' => Blob.valueOf('bytes')
        });
        Id caseId = [SELECT ParentId FROM EmailMessage WHERE Id = :emId].ParentId;

        MirrorEmailAttachmentsToCase.Request req = new MirrorEmailAttachmentsToCase.Request();
        req.emailMessageId = emId;
        req.caseId = caseId;

        Test.startTest();
        MirrorEmailAttachmentsToCase.mirror(new List<MirrorEmailAttachmentsToCase.Request>{req});
        Test.stopTest();

        Integer caseLinks = [
            SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :caseId
        ];
        System.assertEquals(1, caseLinks);
    }
}
