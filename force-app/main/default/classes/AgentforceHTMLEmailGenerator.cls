public class AgentforceHTMLEmailGenerator {

    // =========================
    // CONFIG
    // =========================
    private static Marketing_Studio_Config__mdt getConfig() {
        List<Marketing_Studio_Config__mdt> configs = [
            SELECT Workspace_ID__c,
                   Brand_Key__c,
                   Named_Credential_API_Name__c,
                   Logo_URL__c,
                   Company_Name__c,
                   HTML_Component_Prefix__c
            FROM Marketing_Studio_Config__mdt
            WHERE Is_Active__c = true
            LIMIT 1
        ];
        if (configs.isEmpty()) {
            throw new EmailCreationException('No active Marketing Studio configuration found. Please configure metadata in Setup.');
        }
        Marketing_Studio_Config__mdt cfg = configs[0];
        System.debug('Configuration loaded: WS=' + cfg.Workspace_ID__c + ', Prefix=' + cfg.HTML_Component_Prefix__c);
        return cfg;
    }

    // =========================
    // STATIC RESOURCES
    // =========================
    private static String loadStaticResource(String resourceName) {
        System.debug('Loading Static Resource: ' + resourceName);
        try {
            List<StaticResource> resources = [
                SELECT Id, Body
                FROM StaticResource
                WHERE Name = :resourceName
                LIMIT 1
            ];
            if (resources.isEmpty()) {
                throw new EmailCreationException('Static Resource not found: ' + resourceName + '.');
            }
            return resources[0].Body.toString();
        } catch (Exception e) {
            throw new EmailCreationException('Failed to load Static Resource "' + resourceName + '": ' + e.getMessage());
        }
    }

    // =========================
    // INVOCABLE
    // =========================
    @InvocableMethod(
        label='Generate CMS Email from Campaign HTML'
        description='Reads Campaign.Email_HTML__c and creates sfdc_cms__email in CMS.'
    )
    public static List<EmailGenerationResult> generateEmail(List<EmailGenerationRequest> requests) {
        List<EmailGenerationResult> results = new List<EmailGenerationResult>();
        for (EmailGenerationRequest req : requests) {
            EmailGenerationResult r = new EmailGenerationResult();
            try {
                if (req == null || req.campaignId == null) {
                    throw new EmailCreationException('Campaign Id is required.');
                }

                // 1) Config
                Marketing_Studio_Config__mdt cfg = getConfig();

                // 2) Campaign
                Campaign c = [
                    SELECT Id, Name, Email_HTML__c
                    FROM Campaign
                    WHERE Id = :req.campaignId
                    LIMIT 1
                ];
                if (String.isBlank(c.Email_HTML__c)) {
                    throw new EmailCreationException('Campaign.Email_HTML__c is empty.');
                }

                // 3) Assemble final HTML using the wrapper and one component (raw insert)
                String finalHtml = assembleWithWrapper(cfg, c.Email_HTML__c);

                // 4) Create CMS Email (draft)
                String contentKey = createEmailInCMS(c.Name, finalHtml, cfg);

                r.success = true;
                r.EmailId = contentKey;
                r.message = 'Created CMS email for Campaign ' + c.Id + ' with contentKey=' + contentKey;

            } catch (Exception e) {
                r.success = false;
                r.EmailId = null;
                r.message = 'Error: ' + e.getMessage();
            }
            results.add(r);
        }
        return results;
    }

    // =========================
    // ASSEMBLY (Wrapper + 1 component)
    // =========================
    /**
     * Load wrapper (<Prefix>_Wrapper) i insert:
     *  - {{COMPONENTS}}  -> Campaign.Email_HTML__c (raw)
     *  - {{LOGO_URL}}    -> from CMDT
     *  - {{COMPANY_NAME}}-> from CMDT
     */
    private static String assembleWithWrapper(Marketing_Studio_Config__mdt cfg, String componentHtml) {
        String wrapperResource = cfg.HTML_Component_Prefix__c + '_Wrapper';
        String wrapper = loadStaticResource(wrapperResource);

        // Insert component
        wrapper = wrapper.replace('{{COMPONENTS}}', componentHtml != null ? componentHtml : '');

        // Populate brand placeholder
        wrapper = fillBrandPlaceholders(wrapper, cfg);

        return wrapper;
    }

    private static String fillBrandPlaceholders(String html, Marketing_Studio_Config__mdt cfg) {
        System.debug('Filling brand placeholders...');
        String logoResolved = getImageUrl(cfg.Logo_URL__c);
        html = replacePlaceholder(html, '{{LOGO_URL}}', logoResolved);
        html = replacePlaceholder(html, '{{COMPANY_NAME}}', cfg.Company_Name__c);
        return html;
    }

    private static String replacePlaceholder(String html, String placeholder, String value) {
        if (html == null || placeholder == null) return html;
        String safe = value != null ? value : '';
        return html.replace(placeholder, safe);
    }

    // =========================
    // IMAGE URL HELPER
    // =========================
    private static String getImageUrl(String imageReference) {
        if (String.isBlank(imageReference)) return '';
        if (imageReference.startsWith('http://') || imageReference.startsWith('https://')) {
            return imageReference;
        }
        if (imageReference.startsWith('MC') && imageReference.length() == 28) {
            String baseUrl = System.URL.getOrgDomainUrl().toExternalForm();
            return baseUrl + '/cms/media/' + imageReference;
        }
        return imageReference;
    }

    // =========================
    // CMS CREATE
    // =========================
    private static String createEmailInCMS(String subject, String htmlContent, Marketing_Studio_Config__mdt cfg) {
        System.debug('Creating email in CMS...');

        Map<String, Object> contentBody = new Map<String, Object>{
            'sfdc_cms:variants' => new List<Object>(),
            'subjectLine'       => subject,
            'sfdc_cms:title'    => subject,
            'rawHtml'           => htmlContent,
            'messagePurpose'    => 'promotional'
        };

        Map<String, Object> createRequest = new Map<String, Object>{
            'contentSpaceOrFolderId' => cfg.Workspace_ID__c,
            'title'                  => subject,
            'contentType'            => 'sfdc_cms__email',
            'urlName'                => sanitizeUrlName(subject) + '-' + System.now().getTime(),
            'contentBody'            => contentBody
        };

        HttpRequest req = new HttpRequest();
        String endpoint = 'callout:' + cfg.Named_Credential_API_Name__c + '/services/data/v60.0/connect/cms/contents';
        req.setEndpoint(endpoint);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');

        String body = JSON.serialize(createRequest);
        req.setBody(body);

        Http http = new Http();
        HttpResponse res = http.send(req);

        System.debug('CMS API Response: ' + res.getStatusCode());

        if (res.getStatusCode() == 201) {
            Map<String, Object> response = (Map<String, Object>)JSON.deserializeUntyped(res.getBody());
            String contentKey = (String)response.get('contentKey');
            System.debug('Successfully created email with contentKey: ' + contentKey);
            return contentKey;
        } else {
            System.debug('Failed to create email. Response: ' + res.getBody());
            throw new EmailCreationException('Failed to create email: ' + res.getBody());
        }
    }

    // =========================
    // UTILS
    // =========================
    private static String sanitizeUrlName(String input) {
        if (String.isBlank(input)) return 'email';
        String sanitized = input.toLowerCase()
            .replaceAll('[^a-z0-9]+', '-')
            .replaceAll('^-+', '')
            .replaceAll('-+$', '');
        return sanitized.substring(0, Math.min(sanitized.length(), 80));
    }

    // =========================
    // DTOs
    // =========================
    public class EmailGenerationRequest {
        @InvocableVariable(required=true label='Campaign Id')
        public Id campaignId;
    }

    public class EmailGenerationResult {
        @InvocableVariable(label='Success')
        public Boolean success;
        @InvocableVariable(label='Email ID (Content Key)')
        public String EmailId;
        @InvocableVariable(label='Message')
        public String message;
    }

    public class EmailCreationException extends Exception {}
}
