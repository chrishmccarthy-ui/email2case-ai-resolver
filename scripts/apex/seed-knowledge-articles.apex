// ============================================================
// seed-knowledge-articles.apex
// ------------------------------------------------------------
// Seeds the org with sample published Knowledge articles so the
// SearchKnowledgeForCase SOSL query has something to match
// against in a fresh scratch org or sandbox.
//
// Run with:
//   sf apex run --file scripts/apex/seed-knowledge-articles.apex \
//       --target-org <your-org-alias>
//
// PREREQUISITES (Setup):
//   1. Lightning Knowledge enabled (Setup → Service Setup →
//      Knowledge Setup)
//   2. The Knowledge__kav object exists (created automatically
//      when Lightning Knowledge is enabled)
//   3. A rich-text custom field named Article_Body__c exists on
//      Knowledge__kav. The Draft_Customer_Reply prompt template
//      reads from this field. If yours is named differently,
//      adjust both the field reference below and the template.
//
// IDEMPOTENCY:
//   The script checks for existing articles by UrlName and skips
//   any that already exist, so it's safe to re-run.
//
// ============================================================

// ---- Article definitions ----
List<Map<String, String>> articleData = new List<Map<String, String>>{
    new Map<String, String>{
        'title'   => 'IPS Switch Transaction Rejections - Troubleshooting',
        'urlName' => 'ips-switch-transaction-rejections',
        'summary' => 'How to diagnose and resolve transactions rejected by the IPS Switch.',
        'body'    =>
            '<h2>Overview</h2>' +
            '<p>The IPS Switch routes transactions between core banking systems. When it rejects transactions, ' +
            'the root cause is typically one of three things: routing table misconfiguration, timeout against ' +
            'a downstream processor, or a credential rotation that has not propagated to the switch yet.</p>' +
            '<h2>What to tell the customer</h2>' +
            '<p>Acknowledge the impact (transactions rejected during the alert window) and assure them that ' +
            'transactions are queued for retry — no money has been lost. The operations team is notified ' +
            'automatically when alert volume exceeds the threshold. Expected resolution time is 30 minutes ' +
            'for routing/credential issues, up to 4 hours for downstream processor timeouts.</p>' +
            '<h2>Next steps</h2>' +
            '<p>If transactions continue to fail after 30 minutes, the customer should contact Treasury ' +
            'Operations directly using the dedicated escalation line listed in their service agreement.</p>'
    },
    new Map<String, String>{
        'title'   => 'ACTC / LEG4 Transaction Issues - Customer Communication',
        'urlName' => 'actc-leg4-transaction-issues',
        'summary' => 'Customer-facing explanation of ACTC and LEG4 leg failures.',
        'body'    =>
            '<h2>Overview</h2>' +
            '<p>ACTC (Active Transaction Coordinator) processes the second leg of multi-leg transactions ' +
            'against the LEG4 settlement system. When ACTC reports issues with LEG4, the symptom on the ' +
            'customer side is that transactions appear to complete on the front end but reconcile late ' +
            'or with mismatched amounts on the back end.</p>' +
            '<h2>What to tell the customer</h2>' +
            '<p>Apologize for the reconciliation discrepancy and confirm that the funds movement itself has ' +
            'completed. Explain that LEG4 settlement timing can lag the originating leg by up to 60 minutes ' +
            'during high-volume windows. Provide the reconciliation reference number from the Case so they ' +
            'can match it to their statement.</p>' +
            '<h2>Next steps</h2>' +
            '<p>If the discrepancy is still visible 24 hours later, the customer should open a reconciliation ' +
            'ticket through their account manager. Auto-reconciliation jobs run nightly at 02:00 UTC.</p>'
    },
    new Map<String, String>{
        'title'   => 'High-Volume Rejection Windows - General Guidance',
        'urlName' => 'high-volume-rejection-windows',
        'summary' => 'Customer communication for alerts indicating 15-minute rejection windows above threshold.',
        'body'    =>
            '<h2>Overview</h2>' +
            '<p>15-minute rejection-window alerts trigger when the count of rejected transactions in any ' +
            'rolling 15-minute window exceeds the configured threshold for the customer''s tier. The alert ' +
            'is informational — the system continues processing — but reflects a real operational anomaly ' +
            'worth investigating.</p>' +
            '<h2>What to tell the customer</h2>' +
            '<p>Explain the alert as a proactive notification, not an outage. Acknowledge the specific count ' +
            'and time window from the alert email. Note that the operations team has been paged automatically ' +
            'if the window exceeds 2x baseline. Provide a confidence-weighted ETA if the AI extraction has ' +
            'identified a recognizable failure pattern.</p>' +
            '<h2>Next steps</h2>' +
            '<p>Customers can view real-time rejection rates in the Operations Dashboard. If they require ' +
            'pre-emptive notification thresholds, they can request adjustment through their account manager.</p>'
    },
    new Map<String, String>{
        'title'   => 'Generic Transaction Alert Response Template',
        'urlName' => 'generic-transaction-alert-response',
        'summary' => 'Fallback article for transaction alerts where a more specific article does not exist.',
        'body'    =>
            '<h2>Overview</h2>' +
            '<p>Use this article when responding to transaction-alert emails that do not match a specific ' +
            'failure category. Keep the response brief and route the customer to a human agent for ' +
            'detailed investigation.</p>' +
            '<h2>What to tell the customer</h2>' +
            '<p>Confirm the alert was received and the Case was created. State that a specialist will ' +
            'review the alert details and respond within the standard service-level window. Provide the ' +
            'Case number so they can track the conversation.</p>' +
            '<h2>Next steps</h2>' +
            '<p>A specialist will respond within 2 business hours during business days, or 4 hours outside ' +
            'business hours, with a categorized diagnosis and remediation timeline.</p>'
    }
};

// ---- Existence check by UrlName ----
Set<String> requestedUrlNames = new Set<String>();
for (Map<String, String> a : articleData) requestedUrlNames.add(a.get('urlName'));

Set<String> existing = new Set<String>();
for (Knowledge__kav existing_kav : [
    SELECT UrlName FROM Knowledge__kav WHERE UrlName IN :requestedUrlNames
]) {
    existing.add(existing_kav.UrlName);
}

// ---- Verify the body field exists ----
Boolean hasBodyField = Schema.SObjectType.Knowledge__kav.fields.getMap()
    .containsKey('Article_Body__c');
if (!hasBodyField) {
    System.debug(LoggingLevel.WARN,
        'Article_Body__c does not exist on Knowledge__kav. ' +
        'Either create it as a Rich Text Area field, or edit this script ' +
        'to use your org''s actual body field name. Articles will be ' +
        'created without bodies for now.');
}

// ---- Build Draft articles ----
List<Knowledge__kav> toInsert = new List<Knowledge__kav>();
for (Map<String, String> a : articleData) {
    if (existing.contains(a.get('urlName'))) {
        System.debug('Skipping (already exists): ' + a.get('urlName'));
        continue;
    }
    Knowledge__kav kav = new Knowledge__kav(
        Title    = a.get('title'),
        UrlName  = a.get('urlName'),
        Summary  = a.get('summary'),
        Language = 'en_US'
    );
    if (hasBodyField) {
        kav.put('Article_Body__c', a.get('body'));
    }
    toInsert.add(kav);
}

if (toInsert.isEmpty()) {
    System.debug('No new articles to create.');
} else {
    insert toInsert;
    System.debug('Inserted ' + toInsert.size() + ' draft articles.');

    // ---- Publish each one ----
    // Knowledge__kav has KnowledgeArticleId once inserted. Publish via the
    // KbManagement service. Second param = flagAsNew (creates new version
    // if there's already a published one — false on first publish).
    Integer published = 0;
    Integer publishErrors = 0;

    for (Knowledge__kav fresh : [
        SELECT Id, KnowledgeArticleId, Title
        FROM Knowledge__kav
        WHERE Id IN :toInsert
    ]) {
        try {
            KbManagement.PublishingService.publishArticle(fresh.KnowledgeArticleId, true);
            published++;
            System.debug('Published: ' + fresh.Title);
        } catch (Exception ex) {
            publishErrors++;
            System.debug(LoggingLevel.WARN,
                'Could not publish "' + fresh.Title + '": ' + ex.getMessage());
        }
    }

    System.debug('Published ' + published + ' articles. Errors: ' + publishErrors);
}

// ---- Verify with a SOSL search ----
// Simulate what SearchKnowledgeForCase will do at runtime
List<List<SObject>> verification = Search.query(
    'FIND \'IPS Switch\' IN ALL FIELDS ' +
    'RETURNING Knowledge__kav(Id, Title WHERE PublishStatus = \'Online\') ' +
    'LIMIT 10'
);
System.debug('SOSL test ("IPS Switch") returned ' +
    (verification.isEmpty() ? 0 : verification[0].size()) + ' results.');
if (!verification.isEmpty()) {
    for (SObject s : verification[0]) {
        System.debug('  - ' + s.get('Title'));
    }
}

System.debug('Seed script complete. Articles are now searchable by the resolver.');
