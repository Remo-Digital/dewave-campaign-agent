global class CampaignFlowLinkScheduler implements Schedulable {

    global void execute(SchedulableContext sc) {
        // 1) Link
        runLinking();

        // 2) Schedule next run in 2min
        Datetime nextRun = Datetime.now().addMinutes(2);

        String cron = '0 ' +
            String.valueOf(nextRun.minute()) + ' ' +
            String.valueOf(nextRun.hour()) + ' ' +
            String.valueOf(nextRun.day()) + ' ' +
            String.valueOf(nextRun.month()) + ' ? ' +
            String.valueOf(nextRun.year());

        System.schedule('CampaignFlowLinkScheduler_' + nextRun.getTime(),
                        cron,
                        new CampaignFlowLinkScheduler());
    }

    public static void runLinking() {
        // 1) Campaigns that have Flow
        List<Campaign> campaigns = [
            SELECT Id, Marketing_Flow_ApiName__c
            FROM Campaign
            WHERE Marketing_Flow_ApiName__c != null
        ];

        if (campaigns.isEmpty()) {
            return;
        }

        // Map ApiName -> CampaignId
        Map<String, Id> apiNameToCampaignId = new Map<String, Id>();
        for (Campaign c : campaigns) {
            if (!String.isBlank(c.Marketing_Flow_ApiName__c)) {
                apiNameToCampaignId.put(c.Marketing_Flow_ApiName__c, c.Id);
            }
        }

        if (apiNameToCampaignId.isEmpty()) {
            return;
        }

        // 2) FlowRecord without AssociatedRecordId, whose ApiName exists in any Campaign
        List<FlowRecord> flowRecordsToUpdate = [
            SELECT Id, ApiName, AssociatedRecordId
            FROM FlowRecord
            WHERE AssociatedRecordId = null
              AND ApiName IN :apiNameToCampaignId.keySet()
            LIMIT 200
        ];

        if (flowRecordsToUpdate.isEmpty()) {
            return;
        }

        for (FlowRecord fr : flowRecordsToUpdate) {
            Id campaignId = apiNameToCampaignId.get(fr.ApiName);
            if (campaignId != null) {
                fr.AssociatedRecordId = campaignId;
            }
        }

        try {
            update flowRecordsToUpdate;
            System.debug('CampaignFlowLinkScheduler: linked ' +
                         flowRecordsToUpdate.size() + ' FlowRecord(s) to Campaigns.');
        } catch (Exception e) {
            System.debug('CampaignFlowLinkScheduler: failed to link FlowRecords: ' + e.getMessage());
        }
    }
}
