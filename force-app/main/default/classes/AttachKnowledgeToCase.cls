/**
 * AttachKnowledgeToCase
 * --------------------------------------------------------------------
 * Creates a CaseArticle junction record linking a Case to a Knowledge
 * article. Skips silently if the link already exists.
 */
public with sharing class AttachKnowledgeToCase {

    public class Request {
        @InvocableVariable(required=true) public Id caseId;
        @InvocableVariable(required=true) public Id knowledgeArticleId;
    }

    @InvocableMethod(
        label='Attach Knowledge Article to Case'
        description='Creates a CaseArticle record linking the Case and Article'
        callout=false
        category='Email-to-Case AI'
    )
    public static void attach(List<Request> requests) {
        Set<Id> caseIds = new Set<Id>();
        Set<Id> articleIds = new Set<Id>();
        for (Request r : requests) {
            caseIds.add(r.caseId);
            articleIds.add(r.knowledgeArticleId);
        }

        // Read existing junctions to avoid duplicates
        Set<String> existing = new Set<String>();
        for (CaseArticle ca : [
            SELECT CaseId, KnowledgeArticleId
            FROM CaseArticle
            WHERE CaseId IN :caseIds AND KnowledgeArticleId IN :articleIds
        ]) {
            existing.add(String.valueOf(ca.CaseId) + ':' + String.valueOf(ca.KnowledgeArticleId));
        }

        List<CaseArticle> toCreate = new List<CaseArticle>();
        for (Request r : requests) {
            String key = String.valueOf(r.caseId) + ':' + String.valueOf(r.knowledgeArticleId);
            if (existing.contains(key)) continue;
            toCreate.add(new CaseArticle(
                CaseId = r.caseId,
                KnowledgeArticleId = r.knowledgeArticleId
            ));
            existing.add(key); // guard within batch too
        }
        if (!toCreate.isEmpty()) insert toCreate;
    }
}
