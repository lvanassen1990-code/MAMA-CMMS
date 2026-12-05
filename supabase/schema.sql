-- ═══════════════════════════════════════════════════════════════
-- MAMA CMMS — volledig database-schema (multi-tenant)
-- Supabase-project: upsauvbgnvgapnjlosmg
--
-- Principes:
--  • Elk bedrijf (tenant) ziet alleen zijn eigen data: tenant_id + RLS op elke tabel.
--  • tenant_id wordt automatisch ingevuld via private.current_tenant() — de app hoeft niets mee te sturen.
--  • Een gebruiker hoort bij een bedrijf via monteurs.user_id. Inactieve medewerker = geen toegang.
--  • Kerngegevens zijn niet te verwijderen (DELETE ingetrokken), alleen van status te wijzigen.
--  • Elk record: created_by / updated_by / updated_at (wie deed wat).
-- ═══════════════════════════════════════════════════════════════

CREATE SCHEMA IF NOT EXISTS private;
GRANT USAGE ON SCHEMA private TO authenticated;

-- ── Tenants ───────────────────────────────────────────────────
CREATE TABLE tenants (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  naam       text NOT NULL,
  abonnement text NOT NULL DEFAULT 'trial',   -- trial | starter | pro
  status     text NOT NULL DEFAULT 'Actief',  -- Actief | Opgezegd
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Bedrijf van de ingelogde gebruiker. plpgsql zodat monteurs later aangemaakt mag worden.
CREATE FUNCTION private.current_tenant() RETURNS uuid
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  RETURN (SELECT m.tenant_id FROM public.monteurs m
          WHERE m.user_id = auth.uid() AND m.actief LIMIT 1);
END $$;
REVOKE ALL ON FUNCTION private.current_tenant() FROM public;
GRANT EXECUTE ON FUNCTION private.current_tenant() TO authenticated;

CREATE FUNCTION private.stempel() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  NEW.updated_at := now();
  NEW.updated_by := auth.uid();
  RETURN NEW;
END $$;

-- ── Stamgegevens ──────────────────────────────────────────────
CREATE TABLE monteurs (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id  uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  user_id    uuid UNIQUE REFERENCES auth.users(id),  -- login; null = medewerker zonder account
  naam       text NOT NULL,
  email      text,
  rol        text DEFAULT 'Monteur',                 -- Monteur | Manager | Admin | Field
  actief     boolean NOT NULL DEFAULT true,
  created_at timestamptz DEFAULT now(),
  UNIQUE (tenant_id, naam)
);

CREATE TABLE bedrijf (                               -- één rij per tenant
  id        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id) UNIQUE,
  naam text DEFAULT '', contact text DEFAULT '', adres text DEFAULT '', postcode text DEFAULT '',
  plaats text DEFAULT '', email text DEFAULT '', telefoon text DEFAULT ''
);

CREATE TABLE instellingen (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id    uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  sleutel      text NOT NULL,
  label        text,
  omschrijving text,
  waarde       text,                                 -- 'true' / 'false' als tekst
  created_at   timestamptz DEFAULT now(),
  UNIQUE (tenant_id, sleutel)
);

CREATE TABLE license_keys (                          -- MAMA Field: sleutel = wachtwoord van het Field-account
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id    uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  license_key  text NOT NULL UNIQUE,
  company_name text NOT NULL,
  field_email  text,                                 -- e-mail van het gedeelde Field-account
  is_active    boolean NOT NULL DEFAULT true,
  created_at   timestamptz DEFAULT now()
);

CREATE TABLE asset_categories (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam text NOT NULL, actief boolean NOT NULL DEFAULT true, created_at timestamptz DEFAULT now(),
  UNIQUE (tenant_id, naam)
);
CREATE TABLE locaties (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam text NOT NULL, actief boolean NOT NULL DEFAULT true, created_at timestamptz DEFAULT now(),
  UNIQUE (tenant_id, naam)
);
CREATE TABLE departments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam text NOT NULL, eindverantwoordelijke text, actief boolean NOT NULL DEFAULT true,
  created_at timestamptz DEFAULT now(),
  UNIQUE (tenant_id, naam)
);
CREATE TABLE leveranciers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam text NOT NULL, contactpersoon text, email text, telefoon text, plaats text, land text, website text,
  actief boolean NOT NULL DEFAULT true,
  created_at timestamptz DEFAULT now(),
  UNIQUE (tenant_id, naam)
);
CREATE TABLE eenheden (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam text NOT NULL, created_at timestamptz DEFAULT now(),
  soort text NOT NULL DEFAULT 'meter' CHECK (soort IN ('meter','voorraad','beide')),  -- meters vs. voorraad (onderdelen)
  UNIQUE (tenant_id, naam)
);
CREATE TABLE onderdeel_categorieen (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam text NOT NULL, actief boolean NOT NULL DEFAULT true, created_at timestamptz DEFAULT now(),
  UNIQUE (tenant_id, naam)
);
CREATE TABLE magazijnlocaties (              -- stellingvakken voor onderdelen (niet: asset-locaties)
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam text NOT NULL, actief boolean NOT NULL DEFAULT true, created_at timestamptz DEFAULT now(),
  UNIQUE (tenant_id, naam)
);

-- ── Assets ────────────────────────────────────────────────────
-- asset_id is de assetcode (tekst, bv. 'C-01'); verwijzingen gaan via (tenant_id, asset_id),
-- zodat een record nooit aan een asset van een ander bedrijf kan hangen.
CREATE TABLE assets (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id          uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  asset_id           text NOT NULL,
  name               text NOT NULL,
  model              text,
  category           text,
  location           text,
  department         text,
  parent_id          text,
  status             text DEFAULT 'Operationeel',
  manufacturer       text,
  serial_number      text,
  installation_date  date,
  last_maintenance   date,
  next_maintenance   date,
  responsible_person text,
  notes              text,
  photo_url          text,
  build_year         integer,
  capacity           text,
  location_zone      text,
  manual_url         text,
  pid_url            text,
  certificate_url    text,
  created_at         timestamptz DEFAULT now(),
  UNIQUE (tenant_id, asset_id),
  FOREIGN KEY (tenant_id, parent_id) REFERENCES assets(tenant_id, asset_id) ON UPDATE CASCADE
);

CREATE TABLE parts (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  part_number      text NOT NULL,
  name             text NOT NULL,
  description      text,
  category         text DEFAULT 'Mechanisch',
  unit             text DEFAULT 'stuk',
  stock_qty        numeric(10,2) DEFAULT 0,
  min_stock        numeric(10,2) DEFAULT 1,
  max_stock        numeric(10,2) DEFAULT 10,
  storage_location text,
  supplier         text,                          -- legacy vrije tekst; koppeling via leverancier_id
  leverancier_id   uuid REFERENCES leveranciers(id),
  supplier_ref     text,
  unit_price       numeric(10,2),
  photo_url        text,
  created_at       timestamptz DEFAULT now(),
  UNIQUE (tenant_id, part_number)
);

CREATE TABLE meters (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id            uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam                 text NOT NULL,
  eenheid              text,
  asset_id             text,
  huidige_stand        numeric DEFAULT 0,
  laatste_afgelezen_op date,
  actief               boolean DEFAULT true,
  created_at           timestamptz DEFAULT now(),
  FOREIGN KEY (tenant_id, asset_id) REFERENCES assets(tenant_id, asset_id) ON UPDATE CASCADE
);

-- ── Preventief onderhoud ──────────────────────────────────────
CREATE TABLE maintenance_plans (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id           uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  name                text NOT NULL,
  naam                text GENERATED ALWAYS AS (name) STORED,  -- meters.html en werkinstructies.html selecteren 'naam'
  description         text,
  interval_type       text NOT NULL DEFAULT 'Kwartaal',
  interval_days       integer DEFAULT 90,
  estimated_duration  integer,
  asset_id            text,                      -- legacy: koppeling loopt via asset_maintenance_plans
  meter_naam          text,
  meter_drempel       numeric,
  meter_trigger_stand numeric DEFAULT 0,         -- legacy: stand staat per machine in asset_maintenance_plans
  meter_id            uuid REFERENCES meters(id), -- legacy: plan verwijst via meter_naam
  is_active           boolean DEFAULT true,
  created_at          timestamptz DEFAULT now(),
  FOREIGN KEY (tenant_id, asset_id) REFERENCES assets(tenant_id, asset_id) ON UPDATE CASCADE
);

CREATE TABLE maintenance_tasks (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  plan_id       uuid NOT NULL REFERENCES maintenance_plans(id) ON DELETE CASCADE,
  order_nr      integer NOT NULL DEFAULT 1,
  description   text NOT NULL,
  meter_naam    text,
  drempelwaarde numeric,
  created_at    timestamptz DEFAULT now()
);

CREATE TABLE asset_maintenance_plans (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id  uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  plan_id    uuid NOT NULL REFERENCES maintenance_plans(id) ON DELETE RESTRICT,
  asset_id   text NOT NULL,
  next_due   date,
  meter_trigger_stand numeric DEFAULT 0,          -- meterstand van de laatste meter-WO, per machine
  actief        boolean NOT NULL DEFAULT true,     -- ontkoppelen = actief false, nooit verwijderen
  ontkoppeld_op timestamptz,
  created_at timestamptz DEFAULT now(),
  UNIQUE (plan_id, asset_id),
  FOREIGN KEY (tenant_id, asset_id) REFERENCES assets(tenant_id, asset_id) ON UPDATE CASCADE
);

CREATE TABLE werkinstructies (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id    uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  naam         text NOT NULL,
  omschrijving text,
  versie       integer DEFAULT 1,
  actief       boolean DEFAULT true,
  created_at   timestamptz DEFAULT now()
);

CREATE TABLE werkinstructie_items (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  instructie_id uuid NOT NULL REFERENCES werkinstructies(id),
  label         text NOT NULL,
  type          text NOT NULL DEFAULT 'checkbox',   -- checkbox | meting | keuzelijst
  verplicht     boolean DEFAULT false,
  volgorde      integer DEFAULT 0,
  eenheid       text,
  min_waarde    numeric,
  max_waarde    numeric,
  opties        text,                               -- komma-gescheiden
  meter_naam    text,
  meter_id      uuid REFERENCES meters(id),         -- legacy, wordt nog geselecteerd
  created_at    timestamptz DEFAULT now()
);

CREATE TABLE plan_werkinstructies (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  plan_id       uuid NOT NULL REFERENCES maintenance_plans(id),
  instructie_id uuid NOT NULL REFERENCES werkinstructies(id),
  actief        boolean NOT NULL DEFAULT true,     -- ontkoppelen = actief false, nooit verwijderen
  ontkoppeld_op timestamptz,
  created_at    timestamptz DEFAULT now(),
  UNIQUE (plan_id, instructie_id)
);

-- ── Werkorders ────────────────────────────────────────────────
CREATE TABLE werkorders (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id         uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  wo_number         text NOT NULL,                  -- WO-YYYY-NNNN
  description       text NOT NULL,
  asset_id          text,
  wo_type           text DEFAULT 'Correctief',
  status            text DEFAULT 'Open',
  priority          text DEFAULT 'Normaal',
  assigned_to       text,
  due_date          date,
  notes             text,
  completed_at      timestamptz,
  completed_by      text,
  parent_wo_id      uuid REFERENCES werkorders(id),
  plan_id           uuid REFERENCES maintenance_plans(id),
  werkinstructie_id uuid REFERENCES werkinstructies(id),
  photo_url         text,
  created_at        timestamptz DEFAULT now(),
  UNIQUE (tenant_id, wo_number),
  FOREIGN KEY (tenant_id, asset_id) REFERENCES assets(tenant_id, asset_id) ON UPDATE CASCADE
);

CREATE TABLE werkorder_parts (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id    uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  wo_id        uuid NOT NULL REFERENCES werkorders(id),
  part_id      uuid NOT NULL REFERENCES parts(id),
  qty_reserved numeric(10,2) DEFAULT 0,
  qty_used     numeric(10,2) DEFAULT 0,
  status       text DEFAULT 'Gereserveerd',         -- Gereserveerd | Afigeboekt (sic, zo in de code) | Geannuleerd
  notes        text,
  created_at   timestamptz DEFAULT now()
);

CREATE TABLE werkorder_taken (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  wo_id            uuid NOT NULL REFERENCES werkorders(id),
  order_nr         integer NOT NULL DEFAULT 1,
  omschrijving     text NOT NULL,
  meter_naam       text,
  meter_waarde     numeric,
  voltooid         boolean NOT NULL DEFAULT false,
  voltooid_op      timestamptz,
  ingevulde_waarde text,
  created_at       timestamptz DEFAULT now()
);

CREATE TABLE werkorder_checklist_items (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  wo_id            uuid NOT NULL REFERENCES werkorders(id),
  label            text,
  type             text,
  verplicht        boolean DEFAULT false,
  volgorde         integer,
  eenheid          text,
  min_waarde       numeric,
  max_waarde       numeric,
  opties           text,
  meter_id         uuid REFERENCES meters(id),
  ingevulde_waarde text,
  instructie_id    uuid REFERENCES werkinstructies(id),  -- bron van dit item
  instructie_versie integer,                             -- versie van de instructie bij aanmaken WO
  created_at       timestamptz DEFAULT now()
);

CREATE TABLE werkorder_activity (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id   uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  wo_id       uuid NOT NULL REFERENCES werkorders(id),
  type        text NOT NULL,
  old_status  text,
  new_status  text,
  notitie     text,
  gedaan_door text,
  created_at  timestamptz DEFAULT now()
);

-- ── Storingen & veiligheid ────────────────────────────────────
CREATE TABLE storingen (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id              uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  storing_number         text,                      -- ST-YYYY-NNNN
  description            text NOT NULL,
  asset_id               text,
  priority               text DEFAULT 'Normaal',
  oorzaak_categorie      text,
  herstel_tijd           integer,                   -- minuten
  herhaalstoring         boolean DEFAULT false,
  gemeld_door            text,
  notes                  text,
  status                 text DEFAULT 'Open',
  wo_id                  uuid REFERENCES werkorders(id),
  oplossing_omschrijving text,
  photo_url              text,
  license_key            text,
  reported_by            text,
  resolved_at            timestamptz,
  created_at             timestamptz DEFAULT now(),
  UNIQUE (tenant_id, storing_number),
  FOREIGN KEY (tenant_id, asset_id) REFERENCES assets(tenant_id, asset_id) ON UPDATE CASCADE
);

CREATE TABLE storing_activiteiten (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id    uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  storing_id   uuid NOT NULL REFERENCES storingen(id),
  type         text NOT NULL,
  omschrijving text,
  door         text,
  created_at   timestamptz DEFAULT now()
);

CREATE TABLE safety_reports (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id           uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  report_number       text,                         -- VV-YYYY-NNNN
  description         text NOT NULL,
  location            text,
  risk_level          text,
  gemeld_door         text,
  photo_url           text,
  status              text DEFAULT 'Open',
  license_key         text,
  afgehandeld_door    text,
  afgehandeld_op      timestamptz,
  afhandelingsnotitie text,
  created_at          timestamptz DEFAULT now(),
  UNIQUE (tenant_id, report_number)
);

-- ── Metingen & historie ───────────────────────────────────────
CREATE TABLE meter_readings (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  meter_id         uuid NOT NULL REFERENCES meters(id),
  stand            numeric NOT NULL,
  afgelezen_op     date NOT NULL,
  ingevuld_door    text,
  asset_id         text,
  gecorrigeerd_van numeric,
  created_at       timestamptz DEFAULT now(),
  FOREIGN KEY (tenant_id, asset_id) REFERENCES assets(tenant_id, asset_id) ON UPDATE CASCADE
);

CREATE TABLE maintenance_history (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id        uuid NOT NULL DEFAULT private.current_tenant() REFERENCES tenants(id),
  asset_id         text NOT NULL,
  date             date NOT NULL,
  maintenance_type text DEFAULT 'Preventief',
  description      text NOT NULL,
  technician       text,
  parts_used       text,
  cost             numeric(10,2),
  created_at       timestamptz DEFAULT now(),
  FOREIGN KEY (tenant_id, asset_id) REFERENCES assets(tenant_id, asset_id) ON UPDATE CASCADE
);

-- ── Voor alle tenant-tabellen: RLS, audit-kolommen, index ─────
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'monteurs','bedrijf','instellingen','license_keys','asset_categories','locaties','departments',
    'leveranciers','eenheden','onderdeel_categorieen','magazijnlocaties','assets','parts','meters','maintenance_plans','maintenance_tasks',
    'asset_maintenance_plans','werkinstructies','werkinstructie_items','plan_werkinstructies',
    'werkorders','werkorder_parts','werkorder_taken','werkorder_checklist_items','werkorder_activity',
    'storingen','storing_activiteiten','safety_reports','meter_readings','maintenance_history'
  ] LOOP
    EXECUTE format('ALTER TABLE public.%I ADD COLUMN created_by uuid DEFAULT auth.uid(),
                    ADD COLUMN updated_by uuid, ADD COLUMN updated_at timestamptz', t);
    EXECUTE format('CREATE TRIGGER stempel BEFORE UPDATE ON public.%I
                    FOR EACH ROW EXECUTE FUNCTION private.stempel()', t);
    EXECUTE format('CREATE INDEX ON public.%I (tenant_id)', t);
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY eigen_bedrijf ON public.%I FOR ALL TO authenticated
                    USING (tenant_id = (SELECT private.current_tenant()))
                    WITH CHECK (tenant_id = (SELECT private.current_tenant()))', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon', t);
  END LOOP;
END $$;

-- Kerngegevens worden nooit verwijderd — alleen van status gewijzigd
REVOKE DELETE ON assets, werkorders, werkorder_parts, werkorder_taken, werkorder_checklist_items,
  werkorder_activity, storingen, storing_activiteiten, safety_reports, meter_readings,
  maintenance_history, license_keys, bedrijf, plan_werkinstructies FROM authenticated;

ALTER TABLE tenants ENABLE ROW LEVEL SECURITY;
CREATE POLICY eigen_bedrijf ON tenants FOR SELECT TO authenticated USING (id = (SELECT private.current_tenant()));
REVOKE ALL ON tenants FROM anon;
REVOKE INSERT, UPDATE, DELETE ON tenants FROM authenticated;

-- ── MAMA Field: licentiesleutel → e-mail van het Field-account ──
-- Anoniem aan te roepen; geeft alleen iets terug bij een geldige, actieve sleutel.
CREATE FUNCTION public.field_login_email(p_key text) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT field_email FROM public.license_keys WHERE license_key = p_key AND is_active LIMIT 1
$$;
REVOKE ALL ON FUNCTION public.field_login_email(text) FROM public;
GRANT EXECUTE ON FUNCTION public.field_login_email(text) TO anon, authenticated;

-- ── Nieuw bedrijf aanmaken (alleen beheer: SQL editor / service role) ──
-- Gebruiker eerst aanmaken in Authentication → Users, dan:
--   SELECT private.maak_bedrijf('Bedrijfsnaam', '<user-uuid>', 'Naam beheerder', 'mail@bedrijf.nl');
CREATE FUNCTION private.maak_bedrijf(p_naam text, p_user uuid, p_admin_naam text, p_email text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE t uuid;
BEGIN
  INSERT INTO public.tenants (naam) VALUES (p_naam) RETURNING id INTO t;
  INSERT INTO public.monteurs (tenant_id, user_id, naam, email, rol) VALUES (t, p_user, p_admin_naam, p_email, 'Admin');
  INSERT INTO public.bedrijf (tenant_id, naam, email) VALUES (t, p_naam, p_email);
  INSERT INTO public.instellingen (tenant_id, sleutel, label, omschrijving, waarde) VALUES
    (t, 'storing_auto_opgelost_bij_wo', 'Storing automatisch oplossen bij werkorder aanmaken',
     'Wanneer een werkorder wordt aangemaakt vanuit een storing, wordt de storing automatisch op Opgelost gezet', 'false');
  INSERT INTO public.eenheden (tenant_id, naam, soort) VALUES
    (t,'uur','meter'),(t,'km','meter'),(t,'stuks','beide'),(t,'liter','beide'),(t,'kWh','meter'),
    (t,'m³','meter'),(t,'bar','meter'),(t,'°C','meter'),
    (t,'stuk','voorraad'),(t,'meter','voorraad'),(t,'kg','voorraad'),(t,'set','voorraad');
  INSERT INTO public.locaties (tenant_id, naam) VALUES (t, 'Hoofdlocatie');
  INSERT INTO public.onderdeel_categorieen (tenant_id, naam)
    SELECT t, unnest(ARRAY['Filter','Smering','Afdichting','Elektrisch','Mechanisch','Hydrauliek','Pneumatisch','Koeling']);
  RETURN t;
END $$;
REVOKE ALL ON FUNCTION private.maak_bedrijf(text, uuid, text, text) FROM public;

-- ── Storage: foto's (publiek leesbaar via URL, uploaden alleen ingelogd in eigen map) ──
-- Pad begint met de user-id van de uploader: niet te raden, en niemand overschrijft andermans foto.
INSERT INTO storage.buckets (id, name, public) VALUES
  ('asset-photos', 'asset-photos', true),
  ('mama-photos',  'mama-photos',  true);

CREATE POLICY "upload eigen map" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id IN ('asset-photos','mama-photos') AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "lees eigen map" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id IN ('asset-photos','mama-photos') AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "overschrijf eigen map" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id IN ('asset-photos','mama-photos') AND (storage.foldername(name))[1] = auth.uid()::text);

-- ── Demo-aanvragen vanaf de landingspagina (geen tenant) ──────
CREATE TABLE demo_aanvragen (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  naam          text NOT NULL CHECK (length(naam) BETWEEN 1 AND 200),
  bedrijf       text NOT NULL CHECK (length(bedrijf) BETWEEN 1 AND 200),
  email         text NOT NULL CHECK (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' AND length(email) <= 320),
  telefoon      text NOT NULL CHECK (length(telefoon) BETWEEN 6 AND 40),
  aantal_assets text CHECK (length(aantal_assets) <= 40),
  toestemming   boolean NOT NULL CHECK (toestemming),   -- AVG: zonder toestemming geen record
  status        text NOT NULL DEFAULT 'Nieuw',
  created_at    timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE demo_aanvragen ENABLE ROW LEVEL SECURITY;
CREATE POLICY "publiek mag aanvraag indienen" ON demo_aanvragen FOR INSERT TO anon WITH CHECK (status = 'Nieuw');
REVOKE ALL ON demo_aanvragen FROM anon, authenticated;
GRANT INSERT (naam, bedrijf, email, telefoon, aantal_assets, toestemming) ON demo_aanvragen TO anon;

-- ── Rechten voor ingelogde gebruikers (dit project geeft geen standaardrechten) ──
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'monteurs','bedrijf','instellingen','license_keys','asset_categories','locaties','departments',
    'leveranciers','eenheden','onderdeel_categorieen','magazijnlocaties','assets','parts','meters','maintenance_plans','maintenance_tasks',
    'asset_maintenance_plans','werkinstructies','werkinstructie_items','plan_werkinstructies',
    'werkorders','werkorder_parts','werkorder_taken','werkorder_checklist_items','werkorder_activity',
    'storingen','storing_activiteiten','safety_reports','meter_readings','maintenance_history'
  ] LOOP
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO authenticated', t);
  END LOOP;
END $$;
REVOKE DELETE ON assets, werkorders, werkorder_parts, werkorder_taken, werkorder_checklist_items,
  werkorder_activity, storingen, storing_activiteiten, safety_reports, meter_readings,
  maintenance_history, license_keys, bedrijf, plan_werkinstructies FROM authenticated;
GRANT SELECT ON tenants TO authenticated;
-- TRUNCATE omzeilt RLS: nooit aan app-rollen geven
REVOKE TRUNCATE, TRIGGER, REFERENCES ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
