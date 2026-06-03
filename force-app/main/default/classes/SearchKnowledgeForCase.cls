/**
 * SearchKnowledgeForCase
 * --------------------------------------------------------------------
 * SOSL search over published Knowledge articles using the AI-extracted
 * summary and issue category as search terms. Returns the top match's
 * KnowledgeArticleVersion Id for downstream attachment.
 *
 * Uses Knowledge__kav as the standard Lightning Knowledge object. If
 * your org uses a custom KAV (e.g. FAQ__kav), adjust the SOSL accordingly.
 */
public with sharing class SearchKnowledgeForCase {

    public class Request {
        @InvocableVariable(required=true) public Id caseId;
        @InvocableVariable public String searchTerm;       // override; falls back to AI summary
        @InvocableVariable public String issueCategory;    // optional category boost
    }

    public class Response {
        @InvocableVariable public Id   articleVersionId;
        @InvocableVariable public Id   knowledgeArticleId;
        @InvocableVariable public String title;
        @InvocableVariable public String urlName;
        @InvocableVariable public Boolean found;
    }

    @InvocableMethod(
        label='Search Knowledge for Case'
        description='SOSL-searches published Knowledge using AI-extracted context'
        callout=false
        category='Email-to-Case AI'
    )
    public static List<Response> search(List<Request> requests) {
        List<Response> out = new List<Response>();

        // Hydrate Case context for any request lacking searchTerm
        Set<Id> caseIds = new Set<Id>();
        for (Request r : requests) {
            if (String.isBlank(r.searchTerm)) caseIds.add(r.caseId);
        }
        Map<Id, Case> cases = new Map<Id, Case>();
        if (!caseIds.isEmpty()) {
            cases = new Map<Id, Case>([
                SELECT Id, AI_Summary__c, AI_Issue_Category__c
                FROM Case WHERE Id IN :caseIds
            ]);
        }

        for (Request req : requests) {
            Response resp = new Response();
            resp.found = false;

            String term = req.searchTerm;
            String category = req.issueCategory;
            if (String.isBlank(term) && cases.containsKey(req.caseId)) {
                Case c = cases.get(req.caseId);
                term = c.AI_Summary__c;
                if (String.isBlank(category)) category = c.AI_Issue_Category__c;
            }
            if (String.isBlank(term)) {
                out.add(resp);
                continue;
            }

            // Build SOSL — sanitize for SOSL reserved chars
            String safeTerm = sanitize(term);
            if (String.isNotBlank(category)) {
                safeTerm += ' ' + sanitize(category.replace('_', ' '));
            }

            // Sandbox-safe: empty SOSL returns no records, doesn't throw
            List<List<SObject>> results = Search.query(
                'FIND \'' + safeTerm + '\' IN ALL FIELDS ' +
                'RETURNING Knowledge__kav(Id, KnowledgeArticleId, Title, UrlName ' +
                '   WHERE PublishStatus = \'Online\' AND Language = \'en_US\' ' +
                '   ORDER BY LastPublishedDate DESC LIMIT 5)'
            );

            if (!results.isEmpty() && !results[0].isEmpty()) {
                SObject top = results[0][0];
                resp.articleVersionId   = (Id) top.get('Id');
                resp.knowledgeArticleId = (Id) top.get('KnowledgeArticleId');
                resp.title              = (String) top.get('Title');
                resp.urlName            = (String) top.get('UrlName');
                resp.found              = true;
            }
            out.add(resp);
        }
        return out;
    }

    /** Strips SOSL reserved characters that would throw QueryException. */
    @TestVisible
    private static String sanitize(String s) {
        if (s == null) return '';
        // ? & | ! { } [ ] ( ) ^ ~ * : \ " ' + -
        return s.replaceAll('[?&|!{}\\[\\]()^~*:\\\\"\'+\\-]', ' ')
                .replaceAll('\\s+', ' ')
                .trim();
    }
}
