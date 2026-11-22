-- Application drafts and identity-document metadata are maintained by the
-- onboarding SECURITY DEFINER RPCs. Direct writes would let an applicant alter
-- evidence without following the submission workflow.
REVOKE INSERT, UPDATE, DELETE ON public.hotel_onboarding_drafts FROM PUBLIC, anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.kyc_documents FROM PUBLIC, anon, authenticated;

-- A failed upload may still be cleaned up, but referenced evidence must not be
-- deleted by its owner while a reviewer is relying on it.
DROP POLICY IF EXISTS kyc_documents_storage_delete_own_or_admin ON storage.objects;
CREATE POLICY kyc_documents_storage_delete_own_or_admin
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'kyc-documents'
  AND (
    public.is_system_admin(auth.uid())
    OR (
      (storage.foldername(name))[1] = auth.uid()::text
      AND NOT EXISTS (
        SELECT 1
        FROM public.kyc_documents kd
        WHERE kd.document_url = storage.objects.name
      )
    )
  )
);
