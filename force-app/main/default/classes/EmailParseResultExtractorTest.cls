@IsTest
private class EmailParseResultExtractorTest {

    @IsTest
    static void parsesFullPayload() {
        String json = '```json\n{' +
            '"tableCount": 4,' +
            '"hasIpsSwitchTable": true,' +
            '"hasActcLeg4Table": false,' +
            '"tableSources": {"html": 2, "images": 1, "pdfs": 1},' +
            '"timestamp": "17:20:02",' +
            '"windowStart": "17:05:02",' +
            '"windowEnd": "17:20:02",' +
            '"rejectedTxnCount": 42,' +
            '"primaryIssueCategory": "IPS_SWITCH",' +
            '"summary": "42 transactions rejected by IPS switch.",' +
            '"confidence": 0.91,' +
            '"attachmentDerivedFindings": "PDF revealed root-cause stack trace."' +
            '}\n```';

        EmailParseResultExtractor.Request req = new EmailParseResultExtractor.Request();
        req.jsonResponse = json;

        Test.startTest();
        List<EmailParseResultExtractor.Response> out =
            EmailParseResultExtractor.parse(new List<EmailParseResultExtractor.Request>{req});
        Test.stopTest();

        System.assertEquals(1, out.size());
        EmailParseResultExtractor.Response r = out[0];
        System.assert(r.parseOk, 'Expected successful parse, got: ' + r.parseError);
        System.assertEquals(4, r.tableCount);
        System.assertEquals(true, r.hasIpsSwitchTable);
        System.assertEquals(false, r.hasActcLeg4Table);
        System.assertEquals(2, r.htmlTableCount);
        System.assertEquals(1, r.imageTableCount);
        System.assertEquals(1, r.pdfTableCount);
        System.assertEquals('17:20:02', r.timestampValue);
        System.assertEquals(42, r.rejectedTxnCount);
        System.assertEquals('IPS_SWITCH', r.primaryIssueCategory);
        System.assertEquals(Decimal.valueOf('0.91'), r.confidence);
    }

    @IsTest
    static void parsesWithoutMarkdownFences() {
        String json = '{"tableCount": 1, "hasIpsSwitchTable": false, "hasActcLeg4Table": true}';

        EmailParseResultExtractor.Request req = new EmailParseResultExtractor.Request();
        req.jsonResponse = json;

        List<EmailParseResultExtractor.Response> out =
            EmailParseResultExtractor.parse(new List<EmailParseResultExtractor.Request>{req});

        System.assert(out[0].parseOk);
        System.assertEquals(1, out[0].tableCount);
    }

    @IsTest
    static void handlesNullsGracefully() {
        String json = '{"tableCount": null, "timestamp": null, "rejectedTxnCount": null}';

        EmailParseResultExtractor.Request req = new EmailParseResultExtractor.Request();
        req.jsonResponse = json;

        List<EmailParseResultExtractor.Response> out =
            EmailParseResultExtractor.parse(new List<EmailParseResultExtractor.Request>{req});

        System.assert(out[0].parseOk);
        System.assertEquals(null, out[0].tableCount);
        System.assertEquals(null, out[0].timestampValue);
    }

    @IsTest
    static void recordsParseError() {
        EmailParseResultExtractor.Request req = new EmailParseResultExtractor.Request();
        req.jsonResponse = 'not json at all { broken';

        List<EmailParseResultExtractor.Response> out =
            EmailParseResultExtractor.parse(new List<EmailParseResultExtractor.Request>{req});

        System.assertEquals(false, out[0].parseOk);
        System.assertNotEquals(null, out[0].parseError);
    }
}
