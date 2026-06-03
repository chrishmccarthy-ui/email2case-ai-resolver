/**
 * EmailParseResultExtractor
 * --------------------------------------------------------------------
 * Invocable that parses the JSON string returned by the
 * Parse_Email_Tables_Multimodal prompt template into typed flow
 * variables. Strips markdown fences if the model includes them.
 */
public with sharing class EmailParseResultExtractor {

    public class Request {
        @InvocableVariable(required=true label='Prompt Response JSON')
        public String jsonResponse;
    }

    public class Response {
        @InvocableVariable public Integer  tableCount;
        @InvocableVariable public Boolean  hasIpsSwitchTable;
        @InvocableVariable public Boolean  hasActcLeg4Table;
        @InvocableVariable public Integer  htmlTableCount;
        @InvocableVariable public Integer  imageTableCount;
        @InvocableVariable public Integer  pdfTableCount;
        @InvocableVariable public String   timestampValue;
        @InvocableVariable public String   windowStart;
        @InvocableVariable public String   windowEnd;
        @InvocableVariable public Integer  rejectedTxnCount;
        @InvocableVariable public String   primaryIssueCategory;
        @InvocableVariable public String   summary;
        @InvocableVariable public Decimal  confidence;
        @InvocableVariable public String   attachmentDerivedFindings;
        @InvocableVariable public Boolean  parseOk;
        @InvocableVariable public String   parseError;
    }

    @InvocableMethod(
        label='Parse Email Extraction JSON'
        description='Parses the JSON output from the email parsing prompt template'
        callout=false
        category='Email-to-Case AI'
    )
    public static List<Response> parse(List<Request> requests) {
        List<Response> out = new List<Response>();
        for (Request req : requests) {
            Response r = new Response();
            r.parseOk = false;
            try {
                String cleaned = stripFences(req.jsonResponse);
                Map<String, Object> m =
                    (Map<String, Object>) JSON.deserializeUntyped(cleaned);

                r.tableCount           = toInt(m.get('tableCount'));
                r.hasIpsSwitchTable    = toBool(m.get('hasIpsSwitchTable'));
                r.hasActcLeg4Table     = toBool(m.get('hasActcLeg4Table'));

                if (m.get('tableSources') instanceof Map<String, Object>) {
                    Map<String, Object> ts = (Map<String, Object>) m.get('tableSources');
                    r.htmlTableCount   = toInt(ts.get('html'));
                    r.imageTableCount  = toInt(ts.get('images'));
                    r.pdfTableCount    = toInt(ts.get('pdfs'));
                }

                r.timestampValue           = toStr(m.get('timestamp'));
                r.windowStart              = toStr(m.get('windowStart'));
                r.windowEnd                = toStr(m.get('windowEnd'));
                r.rejectedTxnCount         = toInt(m.get('rejectedTxnCount'));
                r.primaryIssueCategory     = toStr(m.get('primaryIssueCategory'));
                r.summary                  = toStr(m.get('summary'));
                r.confidence               = toDec(m.get('confidence'));
                r.attachmentDerivedFindings = toStr(m.get('attachmentDerivedFindings'));

                r.parseOk = true;
            } catch (Exception e) {
                r.parseError = e.getMessage();
            }
            out.add(r);
        }
        return out;
    }

    private static String stripFences(String s) {
        if (String.isBlank(s)) return '';
        return s.replaceAll('(?s)```json|```', '').trim();
    }

    private static Integer toInt(Object o) {
        if (o == null) return null;
        if (o instanceof Integer) return (Integer) o;
        if (o instanceof Decimal) return ((Decimal) o).intValue();
        try { return Integer.valueOf(String.valueOf(o)); }
        catch (Exception e) { return null; }
    }

    private static Decimal toDec(Object o) {
        if (o == null) return null;
        if (o instanceof Decimal) return (Decimal) o;
        if (o instanceof Integer) return Decimal.valueOf((Integer) o);
        if (o instanceof Double)  return Decimal.valueOf((Double) o);
        try { return Decimal.valueOf(String.valueOf(o)); }
        catch (Exception e) { return null; }
    }

    private static Boolean toBool(Object o) {
        if (o == null) return null;
        if (o instanceof Boolean) return (Boolean) o;
        return Boolean.valueOf(String.valueOf(o));
    }

    private static String toStr(Object o) {
        return o == null ? null : String.valueOf(o);
    }
}
