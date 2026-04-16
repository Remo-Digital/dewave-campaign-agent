public class CampaignMarketingFlowInvoker {

    // ====== INPUT / OUTPUT for Flow ======
    public class Request {
        @InvocableVariable(required=true)
        public Id campaignId;
    }

    public class Result {
        @InvocableVariable
        public String flowId;      // in async will be null
        @InvocableVariable
        public Boolean success;
        @InvocableVariable
        public String errorMessage;
    }

    /**
     * INVOCABLE for Flow / Agentforce
     */
    @InvocableMethod(
        label='Create Marketing Flow for Campaign'
        description='Asynchronously creates a marketing flow for the given Campaign and links CMS email content.'
        category='Marketing Automation'
    )
    public static List<Result> createFlows(List<Request> requests) {
        List<Result> results = new List<Result>();

        for (Request r : requests) {
            Result res = new Result();
            try {
                // Call FUTURE method – new transaction, allowed callout
                createFlowAsync(r.campaignId);

                // since async, no flowId now
                res.flowId = null;
                res.success = true;
                res.errorMessage = null;
            } catch (Exception e) {
                res.flowId = null;
                res.success = false;
                res.errorMessage = e.getMessage();
            }
            results.add(res);
        }
        return results;
    }

    /**
     * FUTURE method that calls CampaignMarketingFlowService
     * – separate transaction, after commit of the previous DML
     */
    @future(callout=true)
    public static void createFlowAsync(Id campaignId) {
        try {
            String flowId = CampaignMarketingFlowService.createFlowForCampaign(campaignId);

            FlowRecord f = [SELECT Id, Name, AssociatedRecordId
            FROM FlowRecord
            WHERE Id = :flowId];

            f.AssociatedRecordId = campaignId;
            update f;
        } catch (Exception e) {
            System.debug('Error creating marketing flow async: ' + e.getMessage());
        }
    }
}
