# email-to-case-ai-resolver

SFDX project that automates Email-to-Case resolution end-to-end. Triggers on
incoming `EmailMessage`, parses tables out of HTML / screenshots / PDFs / CSVs
via a multimodal Flex prompt template, attaches the most relevant Knowledge
article, drafts a customer reply grounded in that article, sends it (or
queues it for human review based on confidence), and closes the active
Case milestone.

## Architecture

```
   Customer email arrives via Email-to-Case
                  │
                  ▼
        Stage 1 Flow (on EmailMessage)
          • Get Case
          • Extract attachments by type
          • Decide: sync or async
            → images/PDFs?  → MultimodalParseQueueable
            → big CSV?      → CsvChunkedReader
            → text-only?    → run Stage 1 prompt template inline
                  │
                  ▼ (Case.AI_Parse_Status__c = Complete)
        Stage 2 Flow (on Case)
          • Parse JSON → typed fields
          • Search Knowledge (SOSL)
          • Attach top article
          • Confidence ≥ 0.85?
            yes → Draft_Customer_Reply prompt → SendCaseReply → close milestone
            no  → set "In Progress", rep opens Quick Action
                  │
                  ▼
        LWC: emailToCaseAiDraftReviewer
          • Shows AI summary + confidence badge
          • Shows attached KB article
          • Editable reply textarea
          • Generate Draft → ConnectApi prompt invocation
          • Send button → SendCaseReply Apex
```

## What's in here

```
force-app/main/default/
├── classes/                            17 Apex (13 prod, 4 test)
│   ├── EmailImageResource               multimodal resource: images
│   ├── EmailPdfResource                 multimodal resource: PDFs
│   ├── EmailTextAttachmentResource      text resource: CSVs / logs
│   ├── EmailAttachmentExtractor         router by file type
│   ├── EmailParseResultExtractor        JSON → typed flow variables
│   ├── CompleteCaseMilestone            CaseMilestone.CompletionDate
│   ├── MirrorEmailAttachmentsToCase     copy ContentDocumentLinks
│   ├── MultimodalParseQueueable         async Anthropic Messages call
│   ├── EnqueueMultimodalParse           flow → queueable bridge
│   ├── CsvChunkedReader                 large-CSV streaming
│   ├── EnqueueCsvChunkedRead            flow → CSV queueable bridge
│   ├── SearchKnowledgeForCase           SOSL over Knowledge__kav
│   ├── SendCaseReply                    Messaging.SingleEmailMessage
│   ├── AttachKnowledgeToCase            CaseArticle creator
│   ├── AiDraftReviewerController        @AuraEnabled backing the LWC
│   └── *Test classes for the above
│
├── genAiPromptTemplates/
│   ├── Parse_Email_Tables_Multimodal    Stage 1 — extract structured data
│   └── Draft_Customer_Reply             Stage 2 — grounded reply draft
│
├── lwc/
│   └── emailToCaseAiDraftReviewer/      Quick Action LWC for rep review
│
├── quickActions/
│   └── Case.Review_AI_Draft_Reply       wires LWC to Case page
│
├── flows/
│   ├── Email_To_Case_AI_Resolver_Stage1   intake + multimodal routing
│   └── Email_To_Case_AI_Resolver_Stage2   parse + KB + draft + send
│
├── externalCredentials/                 Anthropic_Cred, SelfOrg_Cred
├── namedCredentials/                    Anthropic, SelfOrg
├── objects/Case/fields/                 13 AI_* custom fields
└── permissionsets/                      EmailToCase_AI_Admin
```

## Prerequisites

Before deploying, your target org needs:

- **Agentforce / Einstein Generative AI** enabled with a multimodal model
  provisioned. Templates reference `sfdc_ai__DefaultAnthropicClaudeSonnet4` —
  adjust the `<primaryModel>` in both `.genAiPromptTemplate-meta.xml` files
  if your org has a different one.
- **Lightning Knowledge** enabled with the standard `Knowledge__kav` object
  and published articles covering each issue category (IPS_SWITCH, ACTC_LEG4,
  etc.). For custom KAV, edit the SOSL in `SearchKnowledgeForCase.cls` and
  the input definition in `Draft_Customer_Reply`.
- **Entitlements & Milestones** configured on Case (otherwise
  `CompleteCaseMilestone` is a no-op).
- **Email-to-Case** configured and routing alerts to Cases.
- **Anthropic API key** (only for the Queueable fallback path).
- **Org-Wide Email Address** for reply From line (optional; falls back to
  the user the flow runs as).

## Deploy

```bash
# Validate first (no commit, runs tests)
sf project deploy validate \
  --source-dir force-app \
  --test-level RunLocalTests \
  --target-org <your-org-alias>

# Then commit
sf project deploy start \
  --source-dir force-app \
  --test-level RunLocalTests \
  --target-org <your-org-alias>

# Or via the manifest
sf project deploy start \
  --manifest manifest/package.xml \
  --target-org <your-org-alias>
```

## Post-deploy configuration

Six steps in Setup UI after deploy:

### 1. SelfOrg Named Credential URL
Setup → Named Credentials → SelfOrg → set URL to your My Domain.

### 2. Anthropic API key
Setup → Named Credentials → External Credentials → Anthropic_Cred →
Principals → Anthropic_Principal → add custom header parameter:

| Name        | Value          |
|-------------|----------------|
| `x-api-key` | `sk-ant-...`   |

### 3. SelfOrg Connected App (for CSV chunked reading)
Setup → App Manager → New Connected App:
- Enable OAuth Settings; callback URL placeholder OK
- Scopes: `api`, `refresh_token`
- Enable Client Credentials Flow → assign a service user with ContentVersion read

Then External Credentials → SelfOrg_Cred → Principal → add Consumer Key + Secret.

### 4. Assign the permission set
```bash
sf org assign permset --name EmailToCase_AI_Admin --target-org <alias>
```

### 5. Add Quick Action to Case page layout
Object Manager → Case → Page Layouts → Case Layout → Mobile & Lightning Actions →
drag **"Review AI Draft Reply"** into the action bar.

### 6. Verify both prompt templates in Prompt Builder
- **Parse Email Tables (Multimodal)** — Preview with an EmailMessage that
  has attachments. Confirm `{!Image: ...}` / `{!Document: ...}` markers
  resolve as content blocks, not literal text.
- **Draft Customer Reply** — Preview with a Case that has an attached KB
  article. Confirm the article body merges in.

## Activating the flows

Both flows deploy in **Draft** status. After deploy:
1. Setup → Flows → open **Stage 1 (Intake)** → Activate
2. Same for **Stage 2 (Resolve)**

## Seeding Knowledge articles (fresh scratch orgs)

A clean scratch org won't have any published Knowledge articles for the
SOSL search to match against. Run the included seed script to create four
sample articles covering IPS Switch, ACTC/LEG4, high-volume windows, and
a generic fallback:

```bash
sf apex run \
  --file scripts/apex/seed-knowledge-articles.apex \
  --target-org <your-org-alias>
```

The script is idempotent — it skips articles whose `UrlName` already
exists, so it's safe to re-run after edits. It also verifies the
`Article_Body__c` rich-text field is present on `Knowledge__kav` and
warns if it isn't.

## Tuning the confidence threshold

Stage 2 auto-sends when `confidence >= 0.85`. The threshold lives in the
`High_Confidence` rule inside `Email_To_Case_AI_Resolver_Stage2.flow-meta.xml`.
For first-week rollout, bump to `0.95` so almost everything gets human review
and you can measure model accuracy against rep edits before loosening it.

## Testing end-to-end

```apex
// Anonymous Apex — simulate a parse result landing on a real Case
Case c = [SELECT Id FROM Case LIMIT 1];
update new Case(
    Id = c.Id,
    AI_Parse_Result__c = '{"tableCount":3,"hasIpsSwitchTable":true,' +
        '"hasActcLeg4Table":false,"summary":"42 transactions rejected ' +
        'by IPS Switch in the last 15 minutes.","primaryIssueCategory":' +
        '"IPS_SWITCH","confidence":0.9,"rejectedTxnCount":42}',
    AI_Parse_Status__c = 'Complete'
);
```

This triggers Stage 2 directly without needing Stage 1 to fire. AI fields
populate, Knowledge attaches, draft sends, milestone closes — within seconds.

For the LWC review path, set confidence to 0.5 in the JSON above. The Case
stops at "In Progress" with AI fields populated. Open the Case record page,
click **Review AI Draft Reply**, edit the draft, send.

## Known schema caveats

If deploy fails on any of these, the corresponding fix is in the file's
header comment:

- **`GenAiPromptTemplate` Apex input definitions** — uses `apex://ClassName`
  syntax. Some orgs require `apex_class://ClassName` instead.
- **`{!Image: ...}` / `{!Document: ...}` multimodal markers** — verify via
  the Prompt Builder UI's resource editor inline help.
- **`generateMessageForPromptTemplate` flow action** — Stage 2 uses this
  action name; if your org uses something different, update `Generate_Reply`.
- **`Knowledge__kav`** — assumes Lightning Knowledge. For Classic Knowledge
  with custom article types, swap in the right object across
  `SearchKnowledgeForCase`, `AiDraftReviewerController`, and the template.

## What's intentionally NOT included

- **Attachment security scanning** before passing to a model — add as a
  pre-step in Stage 1 if you handle high-risk content
- **Rate limiting** on the Anthropic API — add Platform Cache check in
  `MultimodalParseQueueable` for burst protection
- **Localization** — SOSL filters on `Language = 'en_US'`
- **Audit trail of model edits** — `AI_Parse_Result__c` stores raw JSON
  but not which model version produced it; add an `AI_Model_Version__c`
  field if needed for compliance
