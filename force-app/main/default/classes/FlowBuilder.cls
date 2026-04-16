public class FlowBuilder {

    // =================================
    //  INVOCABLE ENTRY
    // =================================
    @InvocableMethod(
        label='Create Flow From JSON'
        description='Creates a Dewave Marketing flow from JSON definition'
    )
    public static List<FlowCreationResult> createFlowFromJsonInvocable(List<FlowCreationRequest> reqs) {
        List<FlowCreationResult> results = new List<FlowCreationResult>();

        for (FlowCreationRequest req : reqs) {
            FlowCreationResult res = new FlowCreationResult();
            try {
                res.flowId = createFlowFromJson(req.jsonString);
                res.success = true;
            } catch (Exception e) {
                res.success = false;
                res.errorMessage = e.getMessage();
            }
            results.add(res);
        }
        return results;
    }

    public class FlowCreationRequest {
        @InvocableVariable(required=true)
        public String jsonString;
    }

    public class FlowCreationResult {
        @InvocableVariable public String flowId;
        @InvocableVariable public Boolean success;
        @InvocableVariable public String errorMessage;
    }

    // =================================
    //  MAIN ENTRY
    // =================================
    public static String createFlowFromJson(String jsonStr) {
        if (String.isBlank(jsonStr)) {
            throw new FlowBuilderException('JSON string is empty.');
        }

        Map<String,Object> json = (Map<String,Object>)JSON.deserializeUntyped(jsonStr);

        String label       = (String)json.get('flowLabel');
        String apiName     = (String)json.get('flowApiName');
        String processType = (String)json.get('processType'); // optional

        String associatedRecordId = (String)json.get('AssociatedRecordId');

        if (String.isBlank(label))   throw new FlowBuilderException('flowLabel is required in JSON.');
        if (String.isBlank(apiName)) throw new FlowBuilderException('flowApiName is required in JSON.');

        if (String.isBlank(processType)) {
            processType = 'AutoLaunchedFlow';
        }

        List<Object> elements = (List<Object>)json.get('elements');
        if (elements == null || elements.isEmpty()) {
            throw new FlowBuilderException('JSON.elements is required and must contain at least Start and Action.');
        }

        Map<String,Object> startElement  = null;
        Map<String,Object> actionElement = null;

        for (Object o : elements) {
            Map<String,Object> el = (Map<String,Object>)o;
            String type = (String)el.get('elementType');
            if (type == 'start')  startElement  = el;
            if (type == 'action') actionElement = el;
        }

        if (startElement == null) {
            throw new FlowBuilderException('Start element is required in JSON (elementType = "start").');
        }
        if (actionElement == null) {
            throw new FlowBuilderException('At least one action element is required in JSON (elementType = "action").');
        }

        // ====== build main metadata map ======
        Map<String,Object> metadata = new Map<String,Object>();

        metadata.put('apiVersion', 62.0);
        metadata.put('processType', processType);
        metadata.put('status', 'InvalidDraft');
        metadata.put('timeZoneSidKey', 'Europe/Berlin');
        metadata.put('label', label);

        // start + actionCalls
        metadata.put('start', buildStartFromJson(startElement));
        metadata.put('actionCalls', new List<Object>{ buildActionFromJson(actionElement) });

        metadata.put('processMetadataValues', new List<Object>{
            pmv('BuilderType', 'LightningFlowBuilder'),
            pmv('CanvasMode', 'AUTO_LAYOUT_CANVAS'),
            pmv('OriginBuilderType', 'LightningFlowBuilder')
        });

        // body for Tooling /sobjects/Flow
        Map<String,Object> body = new Map<String,Object>{
            'FullName' => apiName,
            'Metadata' => metadata
        };

        String flowId = deploy(body, apiName);

        return flowId;
    }

    // =================================
    //  START element
    // =================================
    private static Map<String,Object> buildStartFromJson(Map<String,Object> element) {
        Map<String,Object> cfg = (Map<String,Object>)element.get('config');

        Map<String,Object> start = new Map<String,Object>();

        start.put('locationX', 50);
        start.put('locationY', 0);

        // connector to action
        String next = (cfg != null) ? (String)cfg.get('nextElement') : null;
        if (!String.isBlank(next)) {
            start.put('connector', new Map<String,Object>{
                'targetReference' => next
            });
        }

        Map<String,Object> schedule = new Map<String,Object>();
        schedule.put('frequency', 'OnActivate');
        start.put('schedule', schedule);

        // key for Data Cloud
        start.put('triggerType', 'Segment');

        return start;
    }

    // =================================
    //  ACTION (sendEmailMessage)
    // =================================
    private static Map<String,Object> buildActionFromJson(Map<String,Object> element) {
        Map<String,Object> cfg = (Map<String,Object>)element.get('config');

        String elementId  = (String)element.get('elementId');
        String label      = (cfg != null) ? (String)cfg.get('label') : null;
        String actionType = (cfg != null) ? (String)cfg.get('actionType') : null;

        if (String.isBlank(label)) {
            label = 'Send Email Message Action';
        }
        if (String.isBlank(actionType)) {
            actionType = 'sendEmailMessage';
        }

        Map<String,Object> action = new Map<String,Object>();
        action.put('name', elementId);
        action.put('label', label);
        action.put('locationX', 0);
        action.put('locationY', 0);
        action.put('actionName', actionType);
        action.put('actionType', actionType);
        action.put('flowTransactionModel', 'CurrentTransaction');
        action.put('nameSegment', actionType);
        action.put('offset', 0);

        // input parameters
        Map<String,Object> params = (cfg != null)
            ? (Map<String,Object>)cfg.get('parameters')
            : new Map<String,Object>();

        List<Object> inputParams = new List<Object>();

        // 1. parameters from JSON (contentId, senderId, tracking, ...)
        if (params != null) {
            for (String key : params.keySet()) {
                Object rawVal = params.get(key);

                Map<String,Object> param = new Map<String,Object>();
                param.put('name', key);

                if (rawVal != null) {
                    Map<String,Object> valueWrapper = new Map<String,Object>();
                    if (rawVal instanceof Boolean) {
                        valueWrapper.put('booleanValue', rawVal);
                    } else {
                        valueWrapper.put('stringValue', String.valueOf(rawVal));
                    }
                    param.put('value', valueWrapper);
                }
                inputParams.add(param);
            }
        }

        // 2. default values like in manually created flow
        if (!hasParam(inputParams, 'senderId')) {
            inputParams.add(new Map<String,Object>{
                'name' => 'senderId',
                'value' => new Map<String,Object>{
                    'stringValue' => UserInfo.getUserId()
                }
            });
        }

        // clickTracking / openTracking default = true
        if (!hasParam(inputParams, 'clickTracking')) {
            inputParams.add(new Map<String,Object>{
                'name' => 'clickTracking',
                'value' => new Map<String,Object>{ 'booleanValue' => true }
            });
        }
        if (!hasParam(inputParams, 'openTracking')) {
            inputParams.add(new Map<String,Object>{
                'name' => 'openTracking',
                'value' => new Map<String,Object>{ 'booleanValue' => true }
            });
        }

        // outreachSourceCodeId & selectedOfferIds – empty parameters
        if (!hasParam(inputParams, 'outreachSourceCodeId')) {
            inputParams.add(new Map<String,Object>{ 'name' => 'outreachSourceCodeId' });
        }
        if (!hasParam(inputParams, 'selectedOfferIds')) {
            inputParams.add(new Map<String,Object>{ 'name' => 'selectedOfferIds' });
        }

        action.put('inputParameters', inputParams);

        // connector (if defined nextElement in JSON)
        String next = (cfg != null) ? (String)cfg.get('nextElement') : null;
        if (!String.isBlank(next)) {
            action.put('connector', new Map<String,Object>{
                'targetReference' => next
            });
        }

        return action;
    }

    private static Boolean hasParam(List<Object> params, String name) {
        for (Object o : params) {
            Map<String,Object> p = (Map<String,Object>)o;
            if ((String)p.get('name') == name) return true;
        }
        return false;
    }

    // =================================
    //  DEPLOY VIA TOOLING API
    // =================================
    private static String deploy(Map<String,Object> body, String apiName) {
        // Config from CMDT
        Marketing_Studio_Config__mdt cfg = [
            SELECT Tooling_Named_Credential_API_Name__c
            FROM Marketing_Studio_Config__mdt
            WHERE Is_Active__c = true
            LIMIT 1
        ];

        if (String.isBlank(cfg.Tooling_Named_Credential_API_Name__c)) {
            throw new FlowBuilderException('Tooling_Named_Credential_API_Name__c is not configured in Marketing_Studio_Config__mdt.');
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:' + cfg.Tooling_Named_Credential_API_Name__c + '/services/data/v62.0/tooling/sobjects/Flow');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setBody(JSON.serialize(body));

        Http http = new Http();
        HttpResponse res = http.send(req);

        System.debug('REQUEST: '  + req.getBody());
        System.debug('RESPONSE: ' + res.getStatusCode() + ' -- ' + res.getBody());

        if (res.getStatusCode() == 201) {
            Map<String,Object> result = (Map<String,Object>)JSON.deserializeUntyped(res.getBody());
            return (String)result.get('id');
        }

        throw new FlowBuilderException('Flow deploy failed: ' + res.getBody());
    }

    // =================================
    //  HELPERS
    // =================================
    private static Map<String,Object> pmv(String name, String val) {
        return new Map<String,Object>{
            'name' => name,
            'value' => new Map<String,Object>{
                'stringValue' => val
            }
        };
    }

    public class FlowBuilderException extends Exception {}
}
