public class CampaignMarketingFlowService {

    // Hard-coded prefix for flow API name
    private static final String FLOW_API_PREFIX = 'MS_MktFlow_';

    public static String createFlowForCampaign(Id campaignId) {

        // 1) Get Campaign
        Campaign c = [
            SELECT Id, Name, Email_Content_ID__c
            FROM Campaign
            WHERE Id = :campaignId
        ];

        if (String.isBlank(c.Email_Content_ID__c)) {
            throw new FlowBuilder.FlowBuilderException(
                'Campaign has no Email_Content_ID__c (CMS ContentKey).'
            );
        }

        // 2) Config – get Workspace_DeveloperName__c from CMDT
        Marketing_Studio_Config__mdt cfg = [
            SELECT Workspace_ID__c,
                   Workspace_DeveloperName__c
            FROM Marketing_Studio_Config__mdt
            WHERE Is_Active__c = true
            LIMIT 1
        ];

        if (cfg == null || String.isBlank(cfg.Workspace_DeveloperName__c)) {
            throw new FlowBuilder.FlowBuilderException(
                'Workspace_DeveloperName__c is not configured in Marketing_Studio_Config__mdt.'
            );
        }

        String workspaceDevName = cfg.Workspace_DeveloperName__c;

        // 3) Build final contentId which expects sendEmailMessage action
        //    marketing--<WorkspaceDevName>.sfdc_cms__email--<ContentKey>
        String fullContentId =
            'marketing--' +
            workspaceDevName +
            '.sfdc_cms__email--' +
            c.Email_Content_ID__c;

        // 4) Timestamp and flow name
        String timestamp = Datetime.now().format('yyyyMMdd_HHmmss', 'Europe/Belgrade');

        String flowLabel = c.Name + ' - ' + timestamp;

        String idFragment = String.valueOf(c.Id).replaceAll('[^a-zA-Z0-9]', '');
        String rawApiName = FLOW_API_PREFIX + idFragment + '_' + timestamp;

        String flowApiName = rawApiName.replaceAll('[^a-zA-Z0-9_]', '_');

        // 5) JSON structure for FlowBuilder
        Map<String, Object> root = new Map<String, Object>();

        root.put('flowLabel', flowLabel);
        root.put('flowApiName', flowApiName);
        root.put('campaignObjective', 'Auto-generated flow for ' + c.Name);
        root.put('flowDescription',
                 'Simple flow: start from segment, send CMS email, then end.');

        root.put('AssociatedRecordId', c.id);

        List<Object> elements = new List<Object>();

        // --- START ELEMENT ---
        Map<String, Object> startElem = new Map<String, Object>();
        startElem.put('elementType', 'start');
        startElem.put('elementId', 'startElement');
        startElem.put('purpose', 'Audience entry from Data Cloud segment');

        Map<String, Object> startCfg = new Map<String, Object>();

        startCfg.put('segmentId', 'CONFIGURE_SEGMENT_IN_UI');
        startCfg.put('objectName', null);
        startCfg.put('nextElement', 'sendEmail1');
        startElem.put('config', startCfg);
        elements.add(startElem);

        // --- ACTION: SEND EMAIL ---
        Map<String, Object> actionElem = new Map<String, Object>();
        actionElem.put('elementType', 'action');
        actionElem.put('elementId', 'sendEmail1');
        actionElem.put('purpose', 'Send initial email for this campaign');

        Map<String, Object> actionCfg = new Map<String, Object>();
        actionCfg.put('label', 'Send Campaign Email');
        actionCfg.put('actionType', 'sendEmailMessage');
        actionCfg.put('nextElement', null);

        Map<String, Object> params = new Map<String, Object>();
        params.put('contentId', fullContentId);

        actionCfg.put('parameters', params);

        actionElem.put('config', actionCfg);
        elements.add(actionElem);

        root.put('elements', elements);

        // 6) Create flow via FlowBuilder class
        String jsonString = JSON.serialize(root);
        String flowId = FlowBuilder.createFlowFromJson(jsonString);

        // 7) Write info back on Campaign – important for linking the Campaign and the Flow
        if (Schema.sObjectType.Campaign.fields.getMap().containsKey('Marketing_Flow_Id__c')) {
            c.put('Marketing_Flow_Id__c', flowId);
        }
        if (Schema.sObjectType.Campaign.fields.getMap().containsKey('Marketing_Flow_ApiName__c')) {
            c.put('Marketing_Flow_ApiName__c', flowApiName);
        }
        update c;

        return flowId;
    }
}
