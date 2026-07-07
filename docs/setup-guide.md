# Email-to-Case AI Resolver Setup Guide

This guide walks you through deploying and configuring the Email-to-Case AI Resolver from scratch. Follow each step in order to ensure a successful setup.

---

## Prerequisites

Before you begin, ensure you have the following:

| Requirement | Details |
|-------------|---------|
| **Salesforce Org** | Developer Edition or Sandbox with Lightning Experience enabled |
| **Salesforce CLI (SFDX)** | Version 2.x or later. Install from [developer.salesforce.com/tools/salesforcecli](https://developer.salesforce.com/tools/salesforcecli) |
| **Anthropic API Key** | Obtain from [console.anthropic.com](https://console.anthropic.com). Required for the multimodal parsing queueable |
| **System Administrator Profile** | Full Setup access for configuring Named Credentials, Flows, and Knowledge |
| **Agentforce / Einstein Generative AI** | Must be enabled in your org with a multimodal model provisioned |

---

## Step 1: Clone the Repository

Open your terminal and run:

```bash
git clone https://github.com/your-org/email-to-case-ai-resolver.git
cd email-to-case-ai-resolver
```

Verify the project structure:

```bash
ls -la
```

You should see `force-app/`, `manifest/`, `scripts/`, and `sfdx-project.json`.

---

## Step 2: Authenticate with Salesforce

Log in to your target org using the Salesforce CLI:

```bash
# For a sandbox or Developer Edition org
sf org login web --alias my-org --instance-url https://login.salesforce.com

# For a sandbox specifically
sf org login web --alias my-sandbox --instance-url https://test.salesforce.com
```

Verify the connection:

```bash
sf org display --target-org my-org
```

---

## Step 3: Deploy the Code

### Option A: Deploy with validation and tests (recommended)

```bash
# First, validate without committing
sf project deploy validate \
  --source-dir force-app \
  --test-level RunLocalTests \
  --target-org my-org

# If validation passes, deploy
sf project deploy start \
  --source-dir force-app \
  --test-level RunLocalTests \
  --target-org my-org
```

### Option B: Deploy using the manifest

```bash
sf project deploy start \
  --manifest manifest/package.xml \
  --target-org my-org
```

### Assign the permission set

```bash
sf org assign permset --name EmailToCase_AI_Admin --target-org my-org
```

---

## Step 4: Configure the Anthropic API Connection

The project uses Named Credentials to securely store and use the Anthropic API key.

### 4a. Create External Credential

1. Go to **Setup** > **Security** > **Named Credentials**
2. Click the **External Credentials** tab
3. Click **New**
4. Configure:
   - **Label**: `Anthropic_Cred`
   - **Name**: `Anthropic_Cred`
   - **Authentication Protocol**: Custom
5. Click **Save**

### 4b. Add the API Key

1. On the External Credential page, scroll to **Principals**
2. Click **New** to create a principal
3. Configure:
   - **Parameter Name**: `Anthropic_Principal`
   - **Sequence Number**: 1
   - **Identity Type**: Named Principal
4. Click **Save**
5. Click **Add** under Authentication Parameters
6. Add a custom header:
   - **Name**: `x-api-key`
   - **Value**: Your Anthropic API key (e.g., `sk-ant-api03-...`)
7. Click **Save**

### 4c. Create Named Credential

1. Go to **Setup** > **Security** > **Named Credentials**
2. Click the **Named Credentials** tab
3. Click **New**
4. Configure:
   - **Label**: `Anthropic`
   - **Name**: `Anthropic`
   - **URL**: `https://api.anthropic.com`
   - **External Credential**: Select `Anthropic_Cred`
   - **Generate Authorization Header**: Unchecked
5. Click **Save**

### 4d. Grant Access via Permission Set

1. Go to **Setup** > **Users** > **Permission Sets**
2. Open **EmailToCase_AI_Admin**
3. Click **External Credential Principal Access**
4. Click **Edit**
5. Add `Anthropic_Cred - Anthropic_Principal` to Enabled External Credential Principals
6. Click **Save**

---

## Step 5: Enable Email-to-Case

### 5a. Turn On Email-to-Case

1. Go to **Setup** > **Feature Settings** > **Service** > **Email-to-Case**
2. Click **Edit**
3. Check **Enable Email-to-Case**
4. Check **Enable On-Demand Service** (recommended for external emails)
5. Click **Save**

### 5b. Create Routing Address

1. Still on the Email-to-Case page, scroll to **Routing Addresses**
2. Click **New**
3. Configure:
   - **Routing Name**: `Support Inbox`
   - **Email Address**: Your support email (e.g., `support@yourcompany.com`)
   - **Save Email Headers**: Checked
   - **Accept Email From**: Leave blank to accept from all
   - **Case Owner**: Select a queue or user
   - **Case Priority**: Normal
   - **Case Origin**: Email
4. Click **Save**
5. Salesforce sends a verification email. Click the link in that email to activate the routing address.

---

## Step 6: Set Up Lightning Knowledge

### 6a. Enable Knowledge

1. Go to **Setup** > **Feature Settings** > **Service** > **Knowledge** > **Knowledge Settings**
2. Click **Enable Knowledge**
3. Select users or profiles that should have Knowledge access
4. Click **Save**

Note: The project expects the standard `Knowledge__kav` object. If you have a custom Knowledge object, update the SOSL queries in `SearchKnowledgeForCase.cls`.

### 6b. Create Sample Articles

For a quick start, run the included seed script:

```bash
sf apex run \
  --file scripts/apex/seed-knowledge-articles.apex \
  --target-org my-org
```

This creates four sample articles:
- **Password Reset** - Steps for resetting account passwords
- **Billing FAQ** - Common billing questions and answers
- **Return Policy** - Product return guidelines
- **Account Setup** - New account configuration guide

Alternatively, create articles manually:

1. Go to the **Knowledge** tab in your app
2. Click **New**
3. Fill in:
   - **Title**: e.g., `Password Reset Guide`
   - **URL Name**: e.g., `password-reset-guide`
   - **Article Body**: The full article content
4. Click **Save** then **Publish**
5. Repeat for each topic your support team handles

---

## Step 7: Activate the Flows

Both flows deploy in **Draft** status. You must activate them manually.

### Activate Email Intake Flow (Stage 1)

1. Go to **Setup** > **Process Automation** > **Flows**
2. Find **Email_To_Case_AI_Resolver_Stage1** (or **Email Intake Flow**)
3. Click to open
4. Click **Activate**

### Activate AI Resolution Flow (Stage 2)

1. In the Flows list, find **Email_To_Case_AI_Resolver_Stage2** (or **AI Resolution Flow**)
2. Click to open
3. Click **Activate**

---

## Step 8: Add the Review Component to Case Page

The `emailToCaseAiDraftReviewer` LWC component lets agents review and send AI-generated replies.

### Add to Lightning Record Page

1. Go to **Setup** > **Object Manager** > **Case**
2. Click **Lightning Record Pages**
3. Open the Case record page you want to modify (or create a new one)
4. In Lightning App Builder:
   - Find **emailToCaseAiDraftReviewer** in the Components panel (under Custom)
   - Drag it to your desired location on the page
5. Click **Save**
6. If prompted, **Activate** the page and assign it to the appropriate profiles/apps

### Alternative: Add as Quick Action

1. Go to **Object Manager** > **Case** > **Buttons, Links, and Actions**
2. Verify **Review_AI_Draft_Reply** action exists
3. Go to **Page Layouts** > your layout
4. Under **Mobile & Lightning Actions**, drag **Review AI Draft Reply** to the action bar
5. Click **Save**

---

## Step 9: Test the System

### Option A: Send a Test Email

1. Send an email to your configured Email-to-Case routing address
2. Include a clear support question, e.g., "How do I reset my password?"
3. Optionally attach a file (image, PDF, or CSV) to test multimodal parsing

### Option B: Create a Case Manually

For faster testing, simulate a parse result directly:

```apex
// Run in Developer Console > Execute Anonymous
Case c = [SELECT Id FROM Case LIMIT 1];
update new Case(
    Id = c.Id,
    AI_Parse_Result__c = '{"tableCount":0,"hasIpsSwitchTable":false,' +
        '"hasActcLeg4Table":false,"summary":"Customer requesting password reset ' +
        'for their account.","primaryIssueCategory":"PASSWORD_RESET",' +
        '"confidence":0.92}',
    AI_Parse_Status__c = 'Complete'
);
```

For testing the LWC review component (low confidence path), use `"confidence":0.5` in the JSON above.

---

## Step 10: Monitor the Results

### Check AI Processing

After a Case is processed, verify these fields are populated:

| Field | Description |
|-------|-------------|
| **AI Summary** | Brief description of the customer issue |
| **AI Issue Category** | Classified category (e.g., PASSWORD_RESET, BILLING) |
| **AI Confidence** | Model confidence score (0.0 - 1.0) |
| **AI Suggested Reply** | Draft response grounded in Knowledge article |
| **AI Parse Status** | Processing status: Pending, Complete, or Error |

### View the Review Component

1. Open a processed Case
2. Look for the **emailToCaseAiDraftReviewer** component or click **Review AI Draft Reply**
3. Behavior depends on confidence:
   - **High confidence (>= 0.85)**: Reply auto-sends, milestone closes
   - **Low confidence (< 0.85)**: Case stays "In Progress", agent reviews and sends manually

### Debug Issues

Check the debug logs if something goes wrong:

```bash
sf apex tail log --target-org my-org
```

---

## Demonstration Script

Use this 5-minute demo flow to showcase the system:

### Minute 1: Setup Overview (30 seconds)
- Show the Case record page with AI fields visible
- Highlight the empty AI Summary, AI Confidence, AI Suggested Reply fields
- "Right now this Case has no AI assistance. Watch what happens when an email arrives."

### Minute 2: Trigger the Flow (1 minute)
- Send a test email OR run the Anonymous Apex to simulate a parse result
- "When an email comes in, Stage 1 extracts data from the email body and any attachments - including images and PDFs using multimodal AI."

### Minute 3: Show AI Processing (1 minute)
- Refresh the Case to show populated AI fields
- Point out: AI Summary accurately captures the issue
- Point out: AI Confidence shows model certainty
- Point out: Knowledge article was automatically attached
- "The system analyzed the email, identified this as a password reset request, found the relevant Knowledge article, and drafted a response."

### Minute 4: Review Component Demo (1.5 minutes)
- Click Review AI Draft Reply
- Show the AI-generated draft grounded in the Knowledge article
- Edit the draft slightly to demonstrate flexibility
- Click Send
- "For lower confidence cases, agents can review and edit before sending. They see exactly why the AI made its recommendation."

### Minute 5: High Confidence Auto-Resolution (1 minute)
- Show a Case where confidence was >= 0.85
- Point to the closed milestone and sent email
- "When the AI is highly confident, it can auto-resolve - freeing agents for complex issues while maintaining quality."

### Key Talking Points
- **Multimodal**: Handles images, PDFs, CSVs - not just text
- **Grounded**: Responses cite your actual Knowledge articles
- **Configurable**: Confidence threshold adjustable for rollout
- **Transparent**: AI reasoning visible to agents for oversight
- **Fast**: Seconds to process, not minutes of manual triage

---

## Troubleshooting

| Issue | Possible Cause | Solution |
|-------|----------------|----------|
| Flow not triggering | Flow not activated | Activate both flows in Setup > Flows |
| "Named Credential not found" error | Missing or misconfigured credential | Verify Anthropic Named Credential exists with correct URL |
| "401 Unauthorized" from Anthropic | Invalid or missing API key | Check x-api-key header in External Credential principal |
| No Knowledge articles found | Articles not published or language mismatch | Publish articles; ensure Language = 'en_US' |
| AI fields not populating | Parse result JSON invalid | Check AI_Parse_Result__c field for valid JSON |
| LWC component not visible | Component not added to page layout | Add via Lightning App Builder or Quick Actions |
| "Insufficient privileges" | Permission set not assigned | Run `sf org assign permset --name EmailToCase_AI_Admin` |
| Multimodal markers showing as text | Model not properly provisioned | Verify in Prompt Builder that `{!Image:...}` renders as content blocks |
| Stage 2 not firing | Stage 1 incomplete or errored | Check AI_Parse_Status__c equals 'Complete' |
| Emails not creating Cases | Email-to-Case not configured | Verify routing address is verified and active |

### Debug Commands

```bash
# View recent debug logs
sf apex tail log --target-org my-org

# Run a specific test class
sf apex run test --class-names MultimodalParseQueueableTest --target-org my-org

# Check flow errors
# Setup > Process Automation > Flow Errors
```

---

## Architecture Reference

For a detailed view of the system architecture and data flow, see:
- [README.md](../README.md) - Architecture diagram and component overview
- [Demo Script with Timing](demo/morgan-stanley/03-Demo-Script-With-Timing.md) - Detailed demo walkthrough

### Quick Architecture Summary

```
Customer Email
      |
      v
Email-to-Case (creates Case + EmailMessage)
      |
      v
Stage 1 Flow (Email_To_Case_AI_Resolver_Stage1)
  - Extracts attachments by type
  - Routes to: MultimodalParseQueueable (images/PDFs)
             CsvChunkedReader (large CSVs)
             Inline prompt (text-only)
  - Sets AI_Parse_Status__c = 'Complete'
      |
      v
Stage 2 Flow (Email_To_Case_AI_Resolver_Stage2)
  - Parses AI_Parse_Result__c JSON
  - Searches Knowledge (SOSL)
  - Attaches top article to Case
  - If confidence >= 0.85: auto-draft, send, close milestone
  - If confidence < 0.85: set "In Progress" for human review
      |
      v
emailToCaseAiDraftReviewer LWC
  - Shows AI summary + confidence badge
  - Displays attached KB article
  - Editable reply textarea
  - Generate Draft / Send buttons
```

---

## Next Steps

After completing setup:

1. **Tune the confidence threshold**: Start with 0.95 to route most cases to human review, then lower as you validate accuracy
2. **Expand Knowledge base**: Add articles for all common support scenarios
3. **Monitor performance**: Track auto-resolution rate vs. manual review rate
4. **Customize categories**: Update the primaryIssueCategory values in the prompt template to match your taxonomy
5. **Set up dashboards**: Use the included dashboard components to visualize AI performance

For questions or issues, refer to the README.md or contact your Salesforce administrator.
