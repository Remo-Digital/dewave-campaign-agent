import { LightningElement, api } from 'lwc';

export default class EmailPreviewRenderer extends LightningElement {
    @api value; // instance of POC_EmailPreview

    renderedCallback() {
        const container = this.template.querySelector('.preview-container');
        if (container && this.value?.htmlBody) {
            container.innerHTML = this.value.htmlBody;
        }
    }
}
