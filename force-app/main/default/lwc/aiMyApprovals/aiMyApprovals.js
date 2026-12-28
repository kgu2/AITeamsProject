import { LightningElement, wire } from "lwc";
import { NavigationMixin, CurrentPageReference } from "lightning/navigation";
import {
  MessageContext,
  subscribe,
  unsubscribe,
  APPLICATION_SCOPE
} from "lightning/messageService";
import changed from "@salesforce/messageChannel/AIApprovalChanged__c";
import inbox from "@salesforce/apex/AIApprovalController.inbox";

export default class AiMyApprovals extends NavigationMixin(LightningElement) {
  filters = [
    "Pending",
    "History",
    "Approved",
    "Rejected",
    "Changes Requested",
    "Cancelled"
  ];
  status = "Pending";
  search = "";
  term = "";
  rows = [];
  pending;
  loading = false;
  error = "";
  more = false;
  pages = [{}];
  generation = 0;
  subscription;
  active = false;
  @wire(MessageContext) context;
  @wire(CurrentPageReference) route(ref) {
    if (!ref) return;
    const here = ref.attributes?.apiName === "My_Approvals";
    if (here && !this.active) this.refresh();
    this.active = here;
  }
  renderedCallback() {
    if (this.context && !this.subscription)
      this.subscription = subscribe(
        this.context,
        changed,
        () => this.refresh(),
        { scope: APPLICATION_SCOPE }
      );
  }
  disconnectedCallback() {
    this.generation++;
    this.active = false;
    if (this.subscription) unsubscribe(this.subscription);
    this.subscription = null;
  }
  get count() {
    return this.pending ?? "—";
  }
  get first() {
    return this.loading || this.pages.length === 1;
  }
  get last() {
    return this.loading || !this.more;
  }
  get empty() {
    return this.term
      ? "No approvals match your search."
      : this.status === "Pending"
        ? "No approvals awaiting your review."
        : "No approvals in this history view.";
  }
  async load() {
    const generation = ++this.generation;
    this.loading = true;
    this.error = "";
    const cursor = this.pages[this.pages.length - 1];
    try {
      const page = await inbox({
        status: this.status,
        search: this.term,
        cursorTime: cursor.time || null,
        cursorId: cursor.id || null
      });
      if (generation !== this.generation) return;
      this.pending = page.pending;
      this.more = page.more;
      this.rows = page.rows.map((row) => ({
        ...row,
        workflow: row.Run__r?.Workflow__r?.Name,
        run: row.Run__r?.Name,
        step: row.Step_Run__r?.Node_Key__c,
        stepName: row.Step_Run__r?.Name,
        sequence: row.Step_Run__r?.Sequence__c,
        attempt: row.Step_Run__r?.Attempt_Number__c,
        reviewer: row.Assigned_To__r?.Name,
        resolved:
          row.Decision_At__c ||
          (row.Status__c === "Cancelled" ? row.LastModifiedDate : null)
      }));
    } catch (e) {
      if (generation !== this.generation) return;
      this.error =
        e.body?.message ||
        "Could not load approvals. Check your access and refresh.";
      this.rows = [];
      this.pending = null;
      this.more = false;
    } finally {
      if (generation === this.generation) this.loading = false;
    }
  }
  refresh() {
    this.pages = [{}];
    this.load();
  }
  filter(e) {
    this.status = e.target.value;
    this.refresh();
  }
  input(e) {
    this.search = e.target.value;
  }
  submit(e) {
    e.preventDefault();
    this.term = this.search.trim();
    this.refresh();
  }
  next() {
    if (this.last) return;
    const row = this.rows[this.rows.length - 1];
    this.pages = [
      ...this.pages,
      {
        id: row.Id,
        time:
          this.status === "Pending" ? row.Requested_At__c : row.LastModifiedDate
      }
    ];
    this.load();
  }
  previous() {
    this.pages = this.pages.slice(0, -1);
    this.load();
  }
  open(e) {
    const { run, step } = e.currentTarget.dataset;
    this[NavigationMixin.Navigate]({
      type: "standard__navItemPage",
      attributes: { apiName: "Run_Monitoring" },
      state: { c__runId: run, c__stepId: step }
    });
  }
}
