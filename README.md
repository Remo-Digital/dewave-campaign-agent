# Dewave Campaign Agent

An Agentforce-powered Salesforce feature that generates, previews, and publishes **Marketing Cloud Next** email campaigns from natural language prompts or uploaded PDF briefs — entirely within the Salesforce chat interface.

> Full documentation: [Confluence — Dewave Campaign Agent](https://dewave.atlassian.net/wiki/spaces/RD/pages/1238106122)

---

## What It Does

A marketing user opens the Agentforce chat and can:

1. Upload a PDF campaign brief or describe the campaign in free text
2. Ask the agent to generate a localised HTML email (DE / EN / FR / IT)
3. Preview the rendered email directly in the chat window
4. Iterate ("change the CTA colour", "make it shorter")
5. Confirm — the agent saves a Campaign record, a CMS Email asset, and a Data Cloud Marketing Flow, all linked together

---

## Architecture

```
Agentforce Agent  →  Salesforce Flows + Apex  →  Marketing Cloud CMS + Data Cloud
(conversation)       (orchestration, records)     (email assets, marketing flows)
```

**Agent actions:** Query PDF · Generate HTML · Preview Email · Save Campaign  
**Supported locales:** `de-CH` · `en-CH` · `fr-CH` · `it-CH`

---

## Project Structure

```
force-app/main/default/
├── classes/
│   ├── AgentforceHTMLEmailGenerator.cls   # Creates CMS email assets via CMS API
│   ├── FlowBuilder.cls                    # Creates Marketing Flows via Tooling API
│   ├── CampaignMarketingFlowService.cls   # Builds flow JSON for a Campaign
│   ├── CampaignMarketingFlowInvoker.cls   # @InvocableMethod + @future wrapper
│   ├── CampaignFlowLinkScheduler.cls      # Links FlowRecord.AssociatedRecordId to Campaign
│   └── POC_EmailPreview.cls               # Apex value object for LWC email preview
├── flows/
│   ├── POC_Generate_Email_Preview_From_Generated_HTML.flow-meta.xml  # Preview action
│   ├── POC_Generate_And_Save_Campaign_Email.flow-meta.xml            # Save action
│   └── POC_Generate_Email_From_Campaign.flow-meta.xml                # Record trigger
├── lwc/
│   └── emailPreviewRenderer/              # Agentforce output component (c__emailPreview)
├── genAiPromptTemplates/
│   └── POC_Dewave_Email_From_Brief.genAiPromptTemplate-meta.xml
├── customMetadata/
│   └── Marketing_Studio_Config.Default.md-meta.xml  # Runtime config (workspace, credentials, branding)
├── objects/Campaign/fields/               # 5 custom fields on Campaign
├── namedCredentials/
│   ├── MS_CMS_NC.namedCredential-meta.xml     # CMS API OAuth credential
│   └── SF_Tooling_NC.namedCredential-meta.xml # Tooling API OAuth credential
├── authproviders/
│   ├── CMS_SF_AuthProvider.authprovider-meta.xml
│   └── Tooling_Self.authprovider-meta.xml
├── permissionsets/
│   └── Dewave_Campaign_Agent.permissionset-meta.xml
└── staticresources/
    └── emaiilTemplate_Wrapper.html        # HTML email wrapper with {{LOGO_URL}}, {{COMPONENTS}}

test-data/
└── campaign-briefs/                       # 14 PDF test briefs (EN/DE/FR/IT)
```

---

## Commands

```bash
# Install dependencies
npm install

# Lint
npm run lint
npm run prettier

# Tests
npm run test               # LWC Jest unit tests
npm run test:unit:coverage # Coverage report

# Deploy to org
sf project deploy start

# Deploy Prompt Template (requires manifest)
sf project deploy start -x manifest/package.xml

# Retrieve from org
sf project retrieve start

# Run anonymous Apex
sf apex run --file scripts/apex/<file>.apex

# Org management
sf org login web -a dewave-campaign-agent
sf org list
sf config set target-org <alias>
sf org open
```

---

## Configuration (`Marketing_Studio_Config__mdt`)

All runtime configuration is stored in the `Default` custom metadata record:

| Field | Current Value | Description |
|---|---|---|
| `Workspace_ID__c` | `0ZuHu0000022mW9KAI` | CMS workspace folder ID |
| `Workspace_DeveloperName__c` | `Default_Content_Workspace` | Must match workspace `apiName` exactly |
| `Named_Credential_API_Name__c` | `MS_CMS_NC` | Named credential for CMS API |
| `Tooling_Named_Credential_API_Name__c` | `SF_Tooling_NC` | Named credential for Tooling API |
| `Logo_URL__c` | `https://dewave.iundf.com/IundF_DEWAVE_positiv.svg` | Email header logo |
| `Company_Name__c` | `Dewave` | Email header company name |
| `HTML_Component_Prefix__c` | `emaiilTemplate` | Static resource prefix (double-i intentional) |

> **Critical:** `Workspace_DeveloperName__c` must match the `apiName` from the CMS API response. Mismatch causes `400 UNKNOWN_EXCEPTION` on flow creation.

---

## Deployment Checklist (new org)

1. `sf project deploy start` — deploy all metadata
2. `sf project deploy start -x manifest/package.xml` — deploy Prompt Template
3. **External Client App Manager** — create *Tooling API App* and *CMS API OAuth App*
4. **Auth Providers** — set consumer key/secret for `Tooling_Self` and `CMS_SF_AuthProvider`
5. **Named Credentials** — update endpoint domain; authenticate both credentials
6. **CMDT** — set `Workspace_ID__c` and `Workspace_DeveloperName__c` for this org's CMS workspace
7. **Permission Set** — assign `Dewave_Campaign_Agent` to Agentforce execution user and admin users
8. **Agentforce Agent** — create agent with topic `Marketing Cloud Campaign`, wire up 4 actions (see below)
9. **Org setup** — Company Information (physical address), DKIM Keys, Communication Subscriptions

---

## Agentforce Agent Configuration

**Setup → Einstein → Agents → New Agent**  
Agent type: **Agentforce Employee Agent**

---

### Topic: Marketing Cloud Campaign

**API Name:** `Marketing_Cloud_Campaign`

**Classification Description:**
```
This topic enables internal users to generate complete email campaigns from natural-language inputs or from PDF files. It connects AI-generated content with automation in Salesforce Marketing Cloud for streamlined campaign creation.
```

**Scope:**
```
Your job is to interpret user intent from natural-language inputs or PDF files, generate campaign content (HTML body), and trigger the Flow (POC_Generate_And_Save_Campaign_Email) to store and publish the campaign. Do not handle tasks outside of campaign creation or Salesforce Marketing Cloud automation.
```

**Instructions** (each added as a separate instruction, in this order):

```
ALWAYS call the 'POC Generate Email Preview From Generated HTML' action to show the email preview. NEVER display the email content as plain text. The preview must be rendered as an HTML email in the chat using the emailPreview Lightning Type before asking the user to save.
```
```
Interpret user intent based on natural-language inputs or PDF files to generate email campaign content.
```
```
If the user wants to create a campaign based on the PDF file, and gives you the name of the file, loop through all of the PDF files (ContentDocument), and offer the user to choose among the files that match the name that the user gave you. Once the user confirms the desired file, use that file to generate a campaign.
```
```
Trigger the Prompt Template (POC_Dewave_Email_From_Brief) to generate the HTML - the email campaign body.
```
```
Before creating a campaign, make sure that you ALWAYS ask the user if he/she wants a campaign only in one specified language, or in other languages too (available languages are English, German, French and Italian). If the user wants more languages too, translate the same HTML in all the specified languages and save it as separate campaigns - a campaign for each language specified.
```
```
Trigger the Flow (POC_Generate_And_Save_Campaign_Email) to store and publish the campaign for each language specified by the user.
```
```
Ensure that all generated content aligns with user-provided input and campaign requirements.
```
```
Let the user know once the campaigns are generated.
```

---

### Conversation Variable

| Field | Value |
|---|---|
| Name | `CurrentEmailHtml` |
| API Name | `CurrentEmailHtml` |
| Description | `Stores the currently generated email HTML, shared across Prompt Template, Preview and Save actions.` |
| Data Type | Text |
| Allow LLM to use value | ☑ **enabled** |

---

### Action 1 — Prompt Template: POC Dewave Email From Brief

**Label:** `POC Dewave Email From Brief`

**Action Instructions:**
```
This template is used as an Action in the Agentforce Agent for generating marketing campaign content (HTML). It collects inputs either from the uploaded PDF file (ContentDocument) if the user instructs so, or from defined inputs provided directly in the chat.
```

**Inputs:**

| # | Name | Instructions | Data Type | Require input | Collect from user | Assign a Variable |
|---|---|---|---|---|---|---|
| 1 | CTA Text | If the user did not instruct you to get inputs from the PDF, this should be populated based on the CTA text provided by the user in the chat. | `lightning__textType` | ☐ | ☑ | *(empty)* |
| 2 | Objective | If the user did not instruct you to get inputs from the PDF, this input should be populated based on the campaign objective and purpose provided by the user in the chat. | `lightning__textType` | ☐ | ☑ | *(empty)* |
| 3 | CTA Link | If the user did not instruct you to get inputs from the PDF, this should be populated based on the CTA link/URL provided by the user in the chat. | `lightning__textType` | ☐ | ☑ | *(empty)* |
| 4 | PDF File | If the user instructed you to get inputs from a PDF file (ContentDocument), get the info from the PDF file. | `lightning__recordInfoType` | ☐ | ☑ | *(empty)* |
| 5 | Locale | If the user did not instruct you to get inputs from the PDF, this should be populated based on the language that the user told you to generate the campaign in. | `lightning__textType` | ☐ | ☑ | *(empty)* |

**Output:**

| # | Name | Instructions | Data Type | Show in conversation | Output Rendering | Map to Variable |
|---|---|---|---|---|---|---|
| 1 | Prompt Response | The prompt response (HTML) generated by the action based on the specified prompt and input. | `lightning__textType` | ☐ | Text | `CurrentEmailHtml` |

---

### Action 2 — Flow: POC Generate Email Preview From Generated HTML

**Label:** `POC Generate Email Preview From Generated HTML`

**Action Instructions:**
```
This action will be called before the 'POC Generate And Save Campaign From Prompt Template' action. Before saving the campaign, always show the preview of the previously generated HTML email body content: 1. Use this action to generate the preview. 2. The result will be rendered using the emailPreview Lightning Type. 3. Ask the user if they want any changes and, if needed, call the preview action again. 4. Only after the user confirms the email is final, trigger the 'POC Generate And Save Campaign From Prompt Template' action to save the campaign with the final HTML stored in the variable 'CurrentEmailHtml'.
```

**Input:**

| Variable | Data Type | Require input | Collect from user | Assign a Variable |
|---|---|---|---|---|
| `varGeneratedHTML` | `lightning__textType` | ☐ | ☐ | `CurrentEmailHtml` |

**Output:**

| Variable | Data Type | Show in conversation | Output Rendering | Map to Variable |
|---|---|---|---|---|
| `varGeneratedHTMLPreview` | `c__emailPreview` | ☑ | `EmailPreview` | `CurrentEmailHtml` |

---

### Action 3 — Flow: POC Generate And Save Campaign From Prompt Template

**Label:** `POC Generate And Save Campaign From Prompt Template`

**Inputs:**

| Variable | Instructions | Data Type | Assign a Variable |
|---|---|---|---|
| `varAudience` | If the user did not want to create a campaign based on the PDF file, collect the target audience from the user's input from the chat. Otherwise, generate it based on the PDF. | `lightning__textType` | *(empty)* |
| `varCTA_Text` | If the user did not want to create a campaign based on the PDF file, collect the text for the CTA button from the user's input from the chat. Otherwise, generate it based on the PDF. | `lightning__textType` | *(empty)* |
| `varCTA_URL` | If the user did not want to create a campaign based on the PDF file, collect the link for the CTA button from the user's input from the chat. Otherwise, generate it based on the PDF. | `lightning__textType` | *(empty)* |
| `varFinalHTMLobj` | Take the value from the variable 'CurrentEmailHtml'. If it is blank, keep this input blank. | `c__emailPreview` | `CurrentEmailHtml` |
| `varLocale` | If the user did not want to create a campaign based on the PDF file, generate the locale based on the user's input of the desired language of the campaign from the chat. Otherwise, generate it based on the PDF. | `lightning__textType` | *(empty)* |
| `varObjective` | If the user did not want to create a campaign based on the PDF file, generate the objective based on the user's description, intention and purpose of the campaign provided through the chat. Otherwise, generate it based on the PDF. | `lightning__textType` | *(empty)* |
| `varSubjectOut` | If the user did not want to create a campaign based on the PDF file, generate the subject (name) for the campaign based on the user's input from the chat, up to 50 characters long. Otherwise, generate it based on the PDF. | `lightning__textType` | *(empty)* |

**Output:**

| Variable | Data Type | Description |
|---|---|---|
| `varCampaignId` | Text | Salesforce ID of the newly created `Campaign` record |
| `varSubjectOut` | Text | Final campaign subject (echoed back to agent) |

**What the flow creates:**
1. A `Brief` record (Name, Description, TargetAudience)
2. A `Campaign` record (Status=Planned, Type=Email, Campaign_Language__c, Email_HTML__c)
3. `POC_Generate_Email_From_Campaign` fires automatically → CMS email asset + Marketing Flow created async

---

## Example Agent Prompt

> *"I have a campaign brief PDF called 'brief_en_annual_summit'. Please generate a marketing email in English (en-CH). The CTA text should be 'Register Now' and the CTA link is https://dewave.iundf.com/en/. Once the email looks good, save the campaign."*

---

## Useful Apex Snippets

```apex
// Check campaigns with content but no flow
List<Campaign> c = [SELECT Id, Name, Email_Content_ID__c, Marketing_Flow_Id__c
                    FROM Campaign WHERE Email_Content_ID__c != null];
for (Campaign camp : c)
    System.debug(camp.Name + ' | flowId=' + camp.Marketing_Flow_Id__c);

// Manually trigger flow creation
CampaignMarketingFlowInvoker.createFlowAsync('701Hu000002VIGEIA4');

// Manually link FlowRecords to Campaigns
CampaignFlowLinkScheduler.runLinking();

// Verify workspace apiName
HttpRequest req = new HttpRequest();
req.setEndpoint('callout:MS_CMS_NC/services/data/v66.0/connect/cms/spaces/0ZuHu0000022mW9KAI');
req.setMethod('GET');
System.debug(new Http().send(req).getBody());
```

---

## Known Limitations

- Marketing Flows are created as `InvalidDraft` — a Data Cloud segment, frequency, data space, and communication subscription must be set in the Flow Builder UI before activation
- CMS email assets are created as drafts — must be published before flows can send
- Gemini 2.5 Flash occasionally wraps HTML output in markdown fences despite prompt instructions

---

## Documentation

- **Confluence:** [Dewave Campaign Agent](https://dewave.atlassian.net/wiki/spaces/RD/pages/1238106122)
- **Reference architecture:** [Sunrise :: Agentforce PoC](https://dewave.atlassian.net/wiki/spaces/RD/pages/1161854978)
