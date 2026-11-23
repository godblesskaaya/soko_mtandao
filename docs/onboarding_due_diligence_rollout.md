# Manager and property onboarding: rollout

Manager access and each property review are separate. A manager submits personal identity information and requests access; a system admin approves the manager account without creating a property. An approved manager can create properties, each of which starts as a draft and needs a separate authority/ownership review. A declaration is not itself proof of verification.

The new migration implements public discovery and booking gates. A property must have an approved or legacy-approved review, be active, have complete property details, and have at least one active room attached to an available, positively priced offering before it is publicly listed or booked. Existing complete properties are recorded as `legacy_approved`; that means their existing access is preserved, not that new evidence was verified. Incomplete existing properties are classified as drafts and will no longer be publicly visible or bookable; a reviewed migration plan and business communication are necessary before applying this change. Material changes to property identity or location invalidate property approval.

The existing payout readiness checks remain separate. A real verified phone and approved payout destination are still required. The production phone service reports unavailable. The mock channel is isolated under `tool/phone_mock/`; it is not included in migrations and cannot set real phone verification or enable payouts. Do not deploy its fixture to a shared or production project.

## Before rollout

- Rehearse all migrations in a disposable production-like Supabase environment, review counts and effects of incomplete/legacy hotel backfill, and test existing application versions, direct APIs and storage permissions. Deploy compatible server migrations before the new app. Prepare a rollback and affected-hotel remediation plan.
- Confirm the existing authority and beneficial-owner requirements and manual review procedure with the responsible operational/compliance and payment teams; the system records a review, not independently verified real-world facts.
- Implement a real verification delivery channel and secure server-side provider before treating a phone as genuinely verified. Never use the test fixture or synthetic users in production.
- Establish audited orphan-upload cleanup and retention: no automatic cleanup worker is included. PDF picking and secure recovery of unsaved KYC text remain future work; current mobile selection uses images.
- Validate Android/iOS devices, accessibility, poor connectivity, camera and image upload. Flutter unit and widget tests and isolated PostgreSQL fixtures do not replace live integration testing.
