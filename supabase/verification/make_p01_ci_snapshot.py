"""Write a synthetic pg-delta archive for the public CI job."""

import json
import sys
from zipfile import ZipFile

files = {
    "extensions/pgcrypto.sql": "CREATE EXTENSION pgcrypto WITH SCHEMA extensions;",
    "public/tables/probe.sql": """
      CREATE TABLE public.p01_probe (
        id uuid PRIMARY KEY,
        owner_id uuid NOT NULL,
        FOREIGN KEY (owner_id) REFERENCES auth.users(id)
      );
      ALTER TABLE public.p01_probe ENABLE ROW LEVEL SECURITY;
      GRANT SELECT, INSERT ON public.p01_probe TO authenticated;
      CREATE POLICY p01_probe_own ON public.p01_probe
        FOR ALL TO authenticated USING (owner_id = (SELECT auth.uid()));
      ALTER PUBLICATION supabase_realtime ADD TABLE public.p01_probe;
    """,
    "storage/policies/probe.sql": """
      CREATE POLICY p01_probe_own_object ON storage.objects
        FOR SELECT TO authenticated
        USING (bucket_id = 'p01-probe' AND owner_id = (SELECT auth.uid())::text);
      CREATE POLICY p01_probe_upload_object ON storage.objects
        FOR INSERT TO authenticated WITH CHECK (
          bucket_id = 'p01-probe' AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
        );
    """,
    "realtime/policies/probe.sql": """
      CREATE POLICY p01_probe_own_topic ON realtime.messages
        FOR SELECT TO authenticated
        USING (extension = 'broadcast' AND realtime.topic() = 'p01:' || (SELECT auth.uid())::text);
    """,
}
manifest = {"formatVersion": 1, "profile": "supabase", "redactSecrets": True, "loadOrder": list(files)}
with ZipFile(sys.argv[1], "w") as archive:
    archive.writestr("p01-ci/.pgdelta-export.json", json.dumps(manifest))
    for filename, sql in files.items():
        archive.writestr("p01-ci/" + filename, sql)
