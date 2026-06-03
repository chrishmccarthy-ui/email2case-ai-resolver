import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import getDraftData from '@salesforce/apex/AiDraftReviewerController.getDraftData';
import generateDraft from '@salesforce/apex/AiDraftReviewerController.generateDraft';
import sendReply from '@salesforce/apex/AiDraftReviewerController.sendReply';

export default class EmailToCaseAiDraftReviewer extends LightningElement {
    @api recordId;

    data = {};
    draft = { toAddress: '', subject: '', body: '' };
    isLoading = true;
    isSending = false;
    isGenerating = false;
    errorMessage = '';

    @wire(getDraftData, { caseId: '$recordId' })
    wiredDraft({ error, data }) {
        if (data) {
            this.data = data;
            this.draft = {
                toAddress: data.replyToAddress || '',
                subject:   data.replySubject || '',
                body:      data.draftBody || ''
            };
            this.isLoading = false;
        } else if (error) {
            this.errorMessage = this.extractError(error);
            this.isLoading = false;
        }
    }

    get isReady() {
        return !this.isLoading;
    }

    get cannotSend() {
        return this.isSending
            || this.isGenerating
            || !this.draft.toAddress
            || !this.draft.subject
            || !this.draft.body
            || this.draft.body.trim().length < 20;
    }

    get generateButtonLabel() {
        return this.isGenerating ? 'Generating…' : 'Generate Draft';
    }

    get knowledgeArticleUrl() {
        return this.data.knowledgeArticleVersionId
            ? '/lightning/r/Knowledge__kav/' + this.data.knowledgeArticleVersionId + '/view'
            : '#';
    }

    get confidenceLabel() {
        if (!this.data.confidence) return '';
        const pct = Math.round(this.data.confidence * 100);
        return `Confidence: ${pct}%`;
    }

    get confidenceClass() {
        if (!this.data.confidence) return '';
        if (this.data.confidence >= 0.85) return 'slds-theme_success';
        if (this.data.confidence >= 0.65) return 'slds-theme_warning';
        return 'slds-theme_error';
    }

    handleToChange(event)      { this.draft.toAddress = event.target.value; }
    handleSubjectChange(event) { this.draft.subject   = event.target.value; }
    handleBodyChange(event)    { this.draft.body      = event.target.value; }

    async handleGenerate() {
        if (this.isGenerating) return;
        this.isGenerating = true;
        this.errorMessage = '';
        try {
            const draftText = await generateDraft({ caseId: this.recordId });
            if (draftText) {
                // The prompt template returns HTML — show it in the textarea
                // as plain text so the rep can edit naturally. The send
                // handler will re-wrap or pass-through depending on shape.
                this.draft = { ...this.draft, body: draftText };
                this.dispatchEvent(new ShowToastEvent({
                    title: 'Draft generated',
                    message: 'Edit as needed, then Send Reply.',
                    variant: 'success'
                }));
            } else {
                this.errorMessage = 'Prompt returned an empty draft.';
            }
        } catch (err) {
            this.errorMessage = this.extractError(err);
        } finally {
            this.isGenerating = false;
        }
    }

    async handleSend() {
        this.isSending = true;
        this.errorMessage = '';
        try {
            await sendReply({
                caseId: this.recordId,
                toAddress: this.draft.toAddress,
                subject: this.draft.subject,
                htmlBody: this.toHtml(this.draft.body),
                replyToEmailMessageId: this.data.originalEmailId
            });
            this.dispatchEvent(new ShowToastEvent({
                title: 'Reply sent',
                message: 'Case auto-resolved and milestone closed.',
                variant: 'success'
            }));
            this.dispatchEvent(new CloseActionScreenEvent());
        } catch (err) {
            this.errorMessage = this.extractError(err);
            this.isSending = false;
        }
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    toHtml(text) {
        // If the rep wrote plain text in the textarea, wrap each line in <p>.
        // If the body already looks like HTML (starts with <), pass through.
        if (!text) return '';
        if (text.trim().startsWith('<')) return text;
        return text.split(/\n\s*\n/)
                   .map(p => '<p>' + p.replace(/\n/g, '<br/>') + '</p>')
                   .join('');
    }

    extractError(err) {
        if (!err) return 'Unknown error';
        if (typeof err === 'string') return err;
        if (err.body && err.body.message) return err.body.message;
        if (err.message) return err.message;
        return JSON.stringify(err);
    }
}
