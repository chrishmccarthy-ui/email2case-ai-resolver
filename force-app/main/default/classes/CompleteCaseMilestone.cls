/**
 * CompleteCaseMilestone
 * --------------------------------------------------------------------
 * Closes the next-due open milestone(s) on the given Case(s).
 * Bulk-safe; pass a list of Case Ids from Flow.
 */
public with sharing class CompleteCaseMilestone {

    public class Request {
        @InvocableVariable(required=true label='Case Id') public Id caseId;
        @InvocableVariable(label='Milestone Type Name (optional)') public String milestoneTypeName;
    }

    @InvocableMethod(
        label='Complete Active Case Milestone'
        description='Stamps CompletionDate=now on open milestones for the given Cases'
        callout=false
        category='Email-to-Case AI'
    )
    public static void complete(List<Request> requests) {
        Set<Id> caseIds = new Set<Id>();
        Map<Id, String> typeFilter = new Map<Id, String>();
        for (Request r : requests) {
            caseIds.add(r.caseId);
            if (String.isNotBlank(r.milestoneTypeName)) {
                typeFilter.put(r.caseId, r.milestoneTypeName);
            }
        }

        List<CaseMilestone> open = [
            SELECT Id, CaseId, MilestoneType.Name, CompletionDate
            FROM CaseMilestone
            WHERE CaseId IN :caseIds
              AND CompletionDate = null
            ORDER BY TargetDate ASC
        ];

        List<CaseMilestone> toUpdate = new List<CaseMilestone>();
        for (CaseMilestone cm : open) {
            String wantedType = typeFilter.get(cm.CaseId);
            if (wantedType != null && !wantedType.equalsIgnoreCase(cm.MilestoneType.Name)) {
                continue;
            }
            cm.CompletionDate = Datetime.now();
            toUpdate.add(cm);
        }
        if (!toUpdate.isEmpty()) update toUpdate;
    }
}
