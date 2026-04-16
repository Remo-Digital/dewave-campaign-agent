# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Salesforce DX project (API v65.0) for **Dewave Campaign Agent** — an Agentforce-powered feature that generates, previews, and saves Marketing Cloud CMS email campaigns from user prompts and PDF briefs inside a Salesforce org. All metadata lives in `force-app/main/default/`.

Confluence: https://dewave.atlassian.net/wiki/spaces/LO/pages/904298503/Sunrise+Agentforce+PoC (reference architecture — originally built for Sunrise, this project is the Dewave adaptation)

## Commands

```bash
# Linting
npm run lint                   # ESLint for Aura + LWC
npm run prettier               # Prettier format check

# Testing
npm run test                   # Run all LWC Jest unit tests
npm run test:unit:watch        # Watch mode
npm run test:unit:coverage     # Coverage report

# Salesforce CLI — deploy / retrieve
sf project deploy start        # Deploy to default org
sf project retrieve start      # Retrieve from org
sf apex run --file scripts/apex/<file>.apex   # Run anonymous Apex
sf data query --query "SELECT ..." --use-tooling-api  # Tooling API query

# Org authorization
sf org login web -a dewave-campaign-agent   # Authorize new org
sf org list                                  # List authorized orgs
sf config set target-org <alias>            # Set default org

# Scratch org setup
sf org create scratch -f config/project-scratch-def.json -a dewave-scratch
sf org open -o dewave-scratch
```

Pre-commit hooks (Husky + lint-staged) automatically run Prettier, ESLint, and Jest before every commit.

**Important:** Prompt Templates (`*.genAiPromptTemplate`) cannot be retrieved or deployed via Org Browser — use Metadata API / `sf project deploy start -x manifest/package.xml`.

## Architecture

### Three-Layer System

```
Agentforce Agent  →  Salesforce Flows + Apex  →  Marketing Cloud CMS
(conversation)       (orchestration, records)     (CMS Email assets)
```

### User Journey (Agentforce chat)

1. User asks agent to generate a campaign from a named PDF or free-text brief.
2. Agent calls **Query Records** action to find the `ContentDocument` (PDF) by name.
3. Agent calls **Prompt Template** `POC_Dewave_Email_From_Brief` to generate HTML email.
4. Agent calls **Preview Flow** → returns `emailPreview` Lightning type rendered in chat (not raw HTML).
5. User iterates ("change CTA button colour…") — agent regenerates and re-previews.
6. User confirms save → Agent calls **Save Flow** → CMS Email asset + Campaign record created per locale.

Supported locales: `de-CH`, `en-CH`, `fr-CH`, `it-CH`. One Campaign record per language is created.

### Agentforce Agent & Topic

Topic name: **"Marketing Cloud Campaign"**

The topic prompt instructs the agent to:
- Detect PDF-brief vs. free-text intent.
- Ask clarifying questions for missing mandatory inputs (locale, CTA, audience).
- Always ask whether to generate one language or multiple (DE/EN/FR/IT).
- Orchestrate actions in order: Query → Generate → Preview → (iterate) → Save.

### Agent Actions

| Action | Type | What it does |
|---|---|---|
| Query PDF | Query Records | Finds `ContentDocument` by name; uses `userSelect` schema so user picks the file |
| Generate HTML | Prompt Template | Calls `POC_Dewave_Email_From_Brief` with locale, CTA, audience, objective, PDF content |
| Preview Email | Flow | Calls `POC_Generate_Email_Preview_From_Generated_HTML`; returns `c__emailPreview` type |
| Save Campaign | Flow | Calls `POC_Generate_And_Save_Campaign_Email`; creates CMS Email + Campaign record per locale |

**Pending refactor (TODO):** The Prompt Template is currently a direct Agent Action. Target state: remove it from Agent Actions and call it only from inside Flows.

### Flows

**`POC_Generate_Email_Preview_From_Generated_HTML`**
- Input: `varGeneratedHTML` (Text)
- Output: `varGeneratedHTMLPreview` — rendered as `c__emailPreview` in Agentforce chat

**`POC_Generate_And_Save_Campaign_Email`**
- Inputs: `CurrentEmailHtml`, `varSubjectOut`, `varCTA_Text`, `varCTA_URL`, `varAudience`, `varLocale`, `varObjective`
- Calls Prompt Template `POC_Dewave_Email_From_Brief` → creates/updates Campaign record + CMS asset

**`POC_Generate_Email_From_Campaign`** (record-triggered, legacy path)
- Fires on `Campaign.Email_HTML__c` field creation
- Calls `AgentforceHTMLEmailGenerator` → `CampaignMarketingFlowInvoker` → `FlowBuilder`

### Key Apex Classes

| Class | Responsibility |
|---|---|
| `AgentforceHTMLEmailGenerator` | Creates CMS email content record via `MS_CMS_NC` named credential |
| `FlowBuilder` | Constructs and deploys Salesforce flows via Tooling API from JSON definitions |
| `CampaignMarketingFlowService` | Builds the flow JSON payload for a given campaign |
| `CampaignMarketingFlowInvoker` | `@InvocableMethod` wrapper — entry point from Flows into the above |
| `CampaignFlowLinkScheduler` | Scheduled Apex for linking generated flows back to campaigns |
| `POC_EmailPreview` | Value object for email preview, consumed by the LWC |

### LWC Component

`emailPreviewRenderer` — Agentforce GenAI output component (`lightning__AgentforceOutput` target). Uses `lwc:dom="manual"` to inject raw HTML into the DOM.

### External Auth & Named Credentials

Two **External Client App Manager** apps must be configured manually (not deployable as metadata):
- **Tooling API App** — OAuth for Tooling API access (self-org)
- **CMS API OAuth App** — OAuth for Marketing Cloud CMS API

Named Credentials (endpoints must be updated to this org's domain):
- **`MS_CMS_NC`** — Bearer token via `CMS_SF_AuthProvider`; `Retry on 401: true`
- **`SF_Tooling_NC`** — Tooling API via `Tooling_Self` self-OAuth

Auth Providers (`CMS_SF_AuthProvider`, `Tooling_Self`) — consumer keys must be generated from the External Client App Manager in this org.

### Configuration

All runtime config lives in **`Marketing_Studio_Config__mdt`** (record: `Default`):
- `Company_Name__c` = `Dewave`
- `Brand_URL__c` = `https://www.dewave.ch`
- `Logo_URL__c` — update to actual Dewave logo URL
- `Workspace_ID__c` — **must be set** to this org's Marketing Cloud Data Cloud workspace ID
- `Workspace_DeveloperName__c` — `POC_Marketing_Workspace` (update if different)
- `HTML_Component_Prefix__c` = `emaiilTemplate` (intentional double-i; matches static resource `emaiilTemplate_Wrapper.html`)
- `Named_Credential_API_Name__c` = `MS_CMS_NC`
- `Tooling_Named_Credential_API_Name__c` = `SF_Tooling_NC`

### Custom Fields on Campaign

`Email_HTML__c`, `Email_Content_ID__c`, `Marketing_Flow_Id__c`, `Marketing_Flow_ApiName__c`, `Campaign_Language__c`

## Deployment Checklist (new org)

1. Deploy Apex classes, Flows, LWC, custom fields, custom metadata, static resources via `sf project deploy start`.
2. Deploy Prompt Template via Metadata API: `sf project deploy start -x manifest/package.xml`.
3. External Client App Manager — create **Tooling API App** and **CMS API OAuth App**, configure OAuth scopes and callback URIs.
4. Auth Providers — bind to external apps; update `consumerKey` in auth provider metadata files.
5. Named Credentials — update `endpoint` in both `.namedCredential-meta.xml` files to this org's domain, then redeploy.
6. Update `Marketing_Studio_Config__mdt.Default` record: set `Workspace_ID__c` and `Logo_URL__c`.
7. Create Agentforce Agent with Topic **"Marketing Cloud Campaign"** and wire up Actions (Query Records, Prompt Template, Preview Flow, Save Flow).
8. Grant Agent Execution User permissions on `ContentDocument`, `Campaign`, and all custom fields.
