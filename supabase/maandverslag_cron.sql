-- Maandverslag automatisch mailen. Eenmalig uitvoeren in Supabase → SQL Editor,
-- NADAT de Edge Function "maandverslag" is gedeployed. Bevat geen geheimen:
-- de sleutel wordt hier in de Vault aangemaakt en alleen daar bewaard.

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Stap 1: een willekeurige sleutel in de Vault zetten (alleen de eerste keer uitvoeren).
select vault.create_secret(encode(extensions.gen_random_bytes(24), 'hex'), 'mr_cron_key');

-- Stap 2: de sleutel tonen. Kopieer hem naar Edge Functions → Secrets als CRON_KEY.
select decrypted_secret from vault.decrypted_secrets where name = 'mr_cron_key';

-- Stap 3: plannen op de 1e en (als reserve) de 2e van elke maand om 07:00 UTC (8:00 of 9:00 in NL).
-- De functie stuurt per maand maar één mail; de 2e doet dus alleen iets als de 1e mislukte.
select cron.schedule('maandverslag', '0 7 1,2 * *', $$
  select net.http_post(
    url := 'https://xvzeipsrbvlknummtydg.supabase.co/functions/v1/maandverslag',
    headers := jsonb_build_object('content-type', 'application/json',
      'x-cron-key', (select decrypted_secret from vault.decrypted_secrets where name = 'mr_cron_key')),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000);
$$);

-- Testmail (bijvoorbeeld voor november), los uitvoeren wanneer je wilt:
-- select net.http_post(
--   url := 'https://xvzeipsrbvlknummtydg.supabase.co/functions/v1/maandverslag',
--   headers := jsonb_build_object('content-type', 'application/json',
--     'x-cron-key', (select decrypted_secret from vault.decrypted_secrets where name = 'mr_cron_key')),
--   body := '{"month":"2026-11","force":true}'::jsonb,
--   timeout_milliseconds := 30000);
-- Resultaat bekijken: select status_code, content from net._http_response order by created desc limit 1;

-- Stoppen: select cron.unschedule('maandverslag');
