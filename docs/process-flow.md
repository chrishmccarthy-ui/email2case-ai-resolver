# Email-to-Case AI Resolver - Process Flow

```
┌─────────────────────────────────────────────────────────────────────────────────┐
│                         EMAIL-TO-CASE AI RESOLVER                               │
└─────────────────────────────────────────────────────────────────────────────────┘

                              ┌──────────────┐
                              │   INCOMING   │
                              │    EMAIL     │
                              └──────┬───────┘
                                     │
                                     ▼
                    ┌────────────────────────────────┐
                    │     SALESFORCE EMAIL-TO-CASE   │
                    │      (Creates Case Record)     │
                    └────────────────┬───────────────┘
                                     │
                                     ▼
                    ┌────────────────────────────────┐
                    │   RECORD-TRIGGERED FLOW #1     │
                    │    (Intake & Attachment        │
                    │        Extraction)             │
                    └────────────────┬───────────────┘
                                     │
                     ┌───────────────┴───────────────┐
                     │                               │
                     ▼                               ▼
        ┌────────────────────┐          ┌────────────────────┐
        │    TEXT-ONLY       │          │   HAS ATTACHMENTS  │
        │      EMAIL         │          │  (Images/PDFs/CSV) │
        └─────────┬──────────┘          └─────────┬──────────┘
                  │                               │
                  │                               ▼
                  │               ┌──────────────────────────────┐
                  │               │  MultimodalParseQueueable    │
                  │               │     (Async Processing)       │
                  │               └──────────────┬───────────────┘
                  │                              │
                  └──────────────┬───────────────┘
                                 │
                                 ▼
                ┌────────────────────────────────────┐
                │         CLAUDE AI ANALYSIS         │
                │  ┌──────────────────────────────┐  │
                │  │  • Parse email content       │  │
                │  │  • Extract key information   │  │
                │  │  • Categorize issue          │  │
                │  │  • Generate summary          │  │
                │  │  • Assess confidence level   │  │
                │  └──────────────────────────────┘  │
                └────────────────┬───────────────────┘
                                 │
                                 ▼
                ┌────────────────────────────────────┐
                │    STORE AI RESULTS IN CASE        │
                │  ┌──────────────────────────────┐  │
                │  │  AI_Parse_Result__c          │  │
                │  │  AI_Summary__c               │  │
                │  │  AI_Issue_Category__c        │  │
                │  │  AI_Confidence__c            │  │
                │  │  AI_Suggested_Reply__c       │  │
                │  └──────────────────────────────┘  │
                └────────────────┬───────────────────┘
                                 │
                                 ▼
                ┌────────────────────────────────────┐
                │   RECORD-TRIGGERED FLOW #2         │
                │      (Resolution Flow)             │
                └────────────────┬───────────────────┘
                                 │
                                 ▼
                ┌────────────────────────────────────┐
                │   SearchKnowledgeForCase (SOSL)    │
                │   • Search Lightning Knowledge     │
                │   • Find matching KB articles      │
                │   • Attach best match to case      │
                └────────────────┬───────────────────┘
                                 │
                                 ▼
                ┌────────────────────────────────────┐
                │        CONFIDENCE CHECK            │
                └────────────────┬───────────────────┘
                                 │
              ┌──────────────────┴──────────────────┐
              │                                     │
              ▼                                     ▼
┌─────────────────────────┐           ┌─────────────────────────┐
│   CONFIDENCE ≥ 85%      │           │   CONFIDENCE < 85%      │
│   (HIGH CONFIDENCE)     │           │   (LOW CONFIDENCE)      │
└───────────┬─────────────┘           └───────────┬─────────────┘
            │                                     │
            ▼                                     ▼
┌─────────────────────────┐           ┌─────────────────────────┐
│   AUTO-RESOLUTION       │           │   HUMAN REVIEW          │
│  ┌───────────────────┐  │           │  ┌───────────────────┐  │
│  │ SendCaseReply     │  │           │  │ Flag for Review   │  │
│  │ (Send AI Reply)   │  │           │  │                   │  │
│  └─────────┬─────────┘  │           │  └─────────┬─────────┘  │
│            ▼            │           │            ▼            │
│  ┌───────────────────┐  │           │  ┌───────────────────┐  │
│  │ CompleteCaseMile- │  │           │  │ LWC Component:    │  │
│  │ stone (Close)     │  │           │  │ emailToCaseAi-    │  │
│  └───────────────────┘  │           │  │ DraftReviewer     │  │
└─────────────────────────┘           │  └─────────┬─────────┘  │
                                      │            ▼            │
                                      │  ┌───────────────────┐  │
                                      │  │ Agent Reviews &   │  │
                                      │  │ Edits AI Draft    │  │
                                      │  └─────────┬─────────┘  │
                                      │            ▼            │
                                      │  ┌───────────────────┐  │
                                      │  │ Send & Close      │  │
                                      │  └───────────────────┘  │
                                      └─────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────────┐
│                              KEY COMPONENTS                                     │
├─────────────────────────────────────────────────────────────────────────────────┤
│  APEX CLASSES                          │  INTEGRATIONS                          │
│  ─────────────                         │  ────────────                          │
│  • MultimodalParseQueueable            │  • Anthropic Claude AI (Named Creds)   │
│  • SearchKnowledgeForCase              │  • Salesforce Email-to-Case            │
│  • AiDraftReviewerController           │  • Lightning Knowledge                 │
│  • SendCaseReply                       │  • Entitlements & Milestones           │
│  • CompleteCaseMilestone               │                                        │
└─────────────────────────────────────────────────────────────────────────────────┘
```
