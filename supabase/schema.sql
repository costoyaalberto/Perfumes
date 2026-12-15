-- =====================================================================
-- Perfumes Tracker — schema completo para Supabase
-- Pega este archivo entero en el SQL Editor de tu proyecto y ejecútalo.
-- Es seguro volver a ejecutarlo (usa IF NOT EXISTS / CREATE OR REPLACE).
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- 1. TABLAS
-- ---------------------------------------------------------------------

create table if not exists tiendas (
  id uuid primary key default gen_random_uuid(),
  nombre text not null unique,
  activa boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists por_probar (
  id uuid primary key default gen_random_uuid(),
  nombre_perfume text not null,
  referencia text,
  created_at timestamptz not null default now()
);

create table if not exists por_probar_tienda (
  id uuid primary key default gen_random_uuid(),
  por_probar_id uuid not null references por_probar(id) on delete cascade,
  tienda_id uuid not null references tiendas(id),
  precio numeric,
  comentario text,
  disponibilidad text not null default 'con_probador'
    check (disponibilidad in ('con_probador', 'sin_probador')),
  modalidad text not null default 'comprar_aqui'
    check (modalidad in ('comprar_aqui', 'solo_probar')),
  created_at timestamptz not null default now(),
  unique(por_probar_id, tienda_id)
);

create table if not exists pendientes_compra (
  id uuid primary key default gen_random_uuid(),
  nombre_perfume text not null,
  referencia text,
  comentario text,
  tienda_probada_id uuid references tiendas(id),
  fecha_prueba date not null default current_date,
  created_at timestamptz not null default now()
);

create table if not exists coleccion (
  id uuid primary key default gen_random_uuid(),
  nombre_perfume text not null,
  referencia text,
  comentario text,
  tienda_compra_id uuid references tiendas(id),
  canal_compra text,
  precio numeric,
  fecha_compra date not null default current_date,
  created_at timestamptz not null default now()
);

create table if not exists lista_negra (
  id uuid primary key default gen_random_uuid(),
  nombre_perfume text not null,
  motivo text not null,
  tienda_probada_id uuid references tiendas(id),
  comentario text,
  fecha date not null default current_date,
  created_at timestamptz not null default now()
);

-- Perfumes que estaban "por probar" pero no se pudieron evaluar en la
-- tienda puntual donde se buscaron: sin stock (motivo='sin_stock') o con
-- stock pero sin probador disponible ahí (motivo='sin_probador'). Se
-- guardan aquí para retomarlos (en esa misma tienda u otra) más adelante.
create table if not exists pendientes_probar (
  id uuid primary key default gen_random_uuid(),
  nombre_perfume text not null,
  referencia text,
  comentario text,
  tienda_agotado_id uuid references tiendas(id),
  fecha date not null default current_date,
  created_at timestamptz not null default now()
);

-- Perfumes que se buscaron en varias tiendas / el mercado en general y no
-- aparecen en ninguna (a diferencia de pendientes_probar, que es "sin
-- stock en ESTA tienda puntual"). No conviene revisarlos seguido, solo
-- de vez en cuando (semanas), por eso van separados.
create table if not exists agotados (
  id uuid primary key default gen_random_uuid(),
  nombre_perfume text not null,
  referencia text,
  comentario text,
  fecha date not null default current_date,
  created_at timestamptz not null default now()
);

-- Snapshot de un perfume justo antes de moverlo a coleccion / lista_negra /
-- pendientes_compra, o de marcarlo sin stock / sin probador, para poder
-- deshacer el movimiento dentro de 48h.
create table if not exists historial_movimientos (
  id uuid primary key default gen_random_uuid(),
  tipo text not null check (tipo in ('rechazo', 'compra', 'pendiente_compra', 'pendiente_a_coleccion', 'sin_stock_fila', 'sin_probador_fila', 'sin_stock_total', 'sin_probador_total')),
  snapshot jsonb not null,
  destino_id uuid not null,
  creado_en timestamptz not null default now(),
  revertido boolean not null default false
);

create table if not exists app_sessions (
  token uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '90 days')
);

create table if not exists app_config (
  id int primary key default 1,
  pin_hash text not null,
  constraint single_row check (id = 1)
);

-- ---------------------------------------------------------------------
-- 1b. MIGRACIONES INCREMENTALES sobre tablas que ya existían en producción
--     (create table if not exists no las toca; se agregan con alter table,
--     también idempotente).
-- ---------------------------------------------------------------------

alter table por_probar add column if not exists destacado boolean not null default false;
alter table pendientes_compra add column if not exists donde_comprar text;
alter table lista_negra add column if not exists referencia text;

-- Tienda fija para perfumes encontrados fuera de las tiendas habituales
-- (puesto ambulante, otra ciudad, etc.) — se anota el detalle en el
-- comentario de cada perfume, no requiere lógica especial aparte.
insert into tiendas (nombre) values ('Otras') on conflict (nombre) do nothing;

-- tienda_probada_id de pendientes_compra es SIEMPRE la tienda donde el
-- perfume era "solo probar" (no se podía comprar ahí, por eso pasó a
-- pendiente en vez de ir directo a Colección) — nunca la tienda donde se
-- planea comprarlo. donde_comprar_tienda_id es un campo aparte, real
-- (FK), opcional, para cuando esa tienda de compra sí es del catálogo;
-- donde_comprar (texto libre) sigue existiendo para "Online", "Otro", etc.
alter table pendientes_compra add column if not exists donde_comprar_tienda_id uuid references tiendas(id);

-- Si alguien ya había escrito el nombre exacto de una tienda del catálogo
-- en el texto libre donde_comprar, lo enlazamos automáticamente.
update pendientes_compra pc
set donde_comprar_tienda_id = t.id
from tiendas t
where pc.donde_comprar_tienda_id is null
  and pc.donde_comprar is not null
  and lower(trim(pc.donde_comprar)) = lower(trim(t.nombre));

-- Prioridad (0-10, un decimal) que le asigna una IA externa al investigar
-- el perfume — es del perfume en sí, no de la tienda puntual.
alter table por_probar add column if not exists prioridad numeric;

-- Si el perfume encontrado en esta tienda era el tester (frasco de muestra,
-- a veces distinto del producto en caja) — recordatorio para pedir
-- específicamente el tester al momento de comprar. Es por tienda porque es
-- una particularidad de esa oportunidad puntual, no del perfume en general.
alter table por_probar_tienda add column if not exists es_tester boolean not null default false;
-- Se traspasa a pendientes_compra cuando pasa por ahí (ver me_gusto), para
-- que el recordatorio siga vigente hasta el momento real de la compra.
alter table pendientes_compra add column if not exists es_tester boolean not null default false;

-- Precio que el perfume tenía en Por Probar, para no perderlo cuando pasa a
-- Pendientes de Compra (modalidad "solo probar"): precios_tiendas guarda una
-- referencia por tienda ([{tienda_id, tienda, precio}], solo las tiendas que
-- tenían precio) y precio_registrado es el "precio esperado" editable (por
-- defecto el de la tienda donde piensa comprarlo, si ya la eligió y tenía
-- precio ahí). Ambas nullable: los pendientes que ya existían quedan vacíos.
alter table pendientes_compra add column if not exists precio_registrado numeric;
alter table pendientes_compra add column if not exists precios_tiendas jsonb;

-- Distingue por qué un perfume salió de "Por Probar" hacia pendientes_probar:
-- 'sin_stock' (no había en esa tienda) o 'sin_probador' (había stock pero
-- no se pudo evaluar ahí). Las filas existentes quedan como 'sin_stock',
-- que es como se usaba la tabla hasta ahora.
alter table pendientes_probar add column if not exists motivo text not null default 'sin_stock'
  check (motivo in ('sin_stock', 'sin_probador'));

-- El precio nunca debería perderse al salir de "Por Probar": sirve de
-- referencia al comparar con otras tiendas mientras se busca el perfume.
alter table pendientes_probar add column if not exists precio numeric;

-- Historial de tiendas ya descartadas (sin stock o sin probador) por
-- perfume, para no volver a asignarlo por error a una tienda que ya se
-- sabía sin stock/sin probador. Se identifica por nombre (no por FK a
-- pendientes_probar/por_probar, que se borran y recrean en cada ciclo).
create table if not exists tiendas_descartadas (
  id uuid primary key default gen_random_uuid(),
  nombre_perfume text not null,
  tienda_id uuid references tiendas(id),
  motivo text not null check (motivo in ('sin_stock', 'sin_probador')),
  fecha date not null default current_date,
  created_at timestamptz not null default now()
);
alter table tiendas_descartadas enable row level security;

-- Repisas físicas donde se guarda cada perfume de la Colección (catálogo
-- fijo, mismo patrón que tiendas, para que el nombre no quede escrito de
-- formas distintas entre 170+ perfumes).
create table if not exists repisas (
  id uuid primary key default gen_random_uuid(),
  nombre text not null unique,
  created_at timestamptz not null default now()
);
alter table repisas enable row level security;

alter table coleccion add column if not exists repisa_id uuid references repisas(id);
-- Nota 1-7 que el usuario le pone a cada perfume a los pocos días de
-- probarlo; define el orden en la repisa y refleja sus gustos.
alter table coleccion add column if not exists nota numeric check (nota >= 1 and nota <= 7);

-- "Sin stock" / "Sin probador" y "Ya lo compré" (tipo 'pendiente_a_coleccion':
-- Pendiente de Compra -> Colección, distinto de 'compra': Por Probar -> Colección)
-- se registran en los movimientos recientes para poder deshacerlos: se amplía el
-- CHECK de historial_movimientos.tipo en una base que ya existía con menos tipos.
-- Idempotente (borra el CHECK de "tipo" que haya y lo vuelve a crear con la lista completa).
do $$
declare
  v_nombre text;
begin
  for v_nombre in
    select conname from pg_constraint
    where conrelid = 'public.historial_movimientos'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%tipo%'
  loop
    execute format('alter table public.historial_movimientos drop constraint %I', v_nombre);
  end loop;
  alter table public.historial_movimientos add constraint historial_movimientos_tipo_check
    check (tipo in ('rechazo', 'compra', 'pendiente_compra', 'pendiente_a_coleccion', 'sin_stock_fila', 'sin_probador_fila', 'sin_stock_total', 'sin_probador_total'));
end $$;


-- ---------------------------------------------------------------------
-- 2. BLOQUEO DE ACCESO DIRECTO
--    RLS activado y SIN políticas para anon/authenticated en ninguna
--    tabla => la API REST de Supabase no devuelve ni acepta nada
--    directamente, ni siquiera con la anon key. Todo pasa por las
--    funciones RPC de la sección 4, que validan el token de sesión.
-- ---------------------------------------------------------------------

alter table tiendas enable row level security;
alter table por_probar enable row level security;
alter table por_probar_tienda enable row level security;
alter table pendientes_compra enable row level security;
alter table pendientes_probar enable row level security;
alter table agotados enable row level security;
alter table coleccion enable row level security;
alter table lista_negra enable row level security;
alter table historial_movimientos enable row level security;
alter table app_sessions enable row level security;
alter table app_config enable row level security;

revoke all on tiendas, por_probar, por_probar_tienda, pendientes_compra,
  pendientes_probar, agotados, coleccion, lista_negra, historial_movimientos,
  app_sessions, app_config
  from anon, authenticated;

-- ---------------------------------------------------------------------
-- 3. FUNCIONES DE SESIÓN / PIN
-- ---------------------------------------------------------------------

create or replace function public.token_valido(p_token uuid)
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1 from app_sessions
    where token = p_token and expires_at > now()
  );
$$;

create or replace function public.check_token(p_token uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_token is null or not token_valido(p_token) then
    raise exception 'Sesión inválida o expirada' using errcode = '28000';
  end if;
end;
$$;

-- Valida el PIN de 4 dígitos y crea una sesión de 90 días.
create or replace function public.validar_pin(p_pin text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_hash text;
  v_token uuid;
begin
  select pin_hash into v_hash from app_config where id = 1;
  if v_hash is null then
    return null;
  end if;
  if v_hash = extensions.crypt(p_pin, v_hash) then
    insert into app_sessions default values returning token into v_token;
    delete from app_sessions where expires_at <= now();
    return v_token;
  else
    return null;
  end if;
end;
$$;

-- ---------------------------------------------------------------------
-- 4. TIENDAS
-- ---------------------------------------------------------------------

create or replace function public.listar_tiendas(p_token uuid)
returns setof tiendas
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query select * from tiendas order by nombre;
end;
$$;

create or replace function public.crear_tienda(p_token uuid, p_nombre text)
returns tiendas
language plpgsql security definer set search_path = public
as $$
declare
  v_row tiendas;
begin
  perform check_token(p_token);
  insert into tiendas (nombre) values (trim(p_nombre)) returning * into v_row;
  return v_row;
end;
$$;

create or replace function public.set_tienda_activa(p_token uuid, p_tienda_id uuid, p_activa boolean)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  update tiendas set activa = p_activa where id = p_tienda_id;
end;
$$;

-- ---------------------------------------------------------------------
-- 5. POR PROBAR
-- ---------------------------------------------------------------------

-- drop porque cambia la forma de la tabla retornada (se agregaron
-- "destacado", "prioridad" y "es_tester") y create or replace no permite eso.
drop function if exists public.listar_por_probar(uuid);
create or replace function public.listar_por_probar(p_token uuid)
returns table (
  por_probar_id uuid,
  nombre_perfume text,
  referencia text,
  destacado boolean,
  prioridad numeric,
  por_probar_tienda_id uuid,
  tienda_id uuid,
  tienda_nombre text,
  precio numeric,
  comentario text,
  disponibilidad text,
  modalidad text,
  es_tester boolean,
  creado timestamptz
)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select pp.id, pp.nombre_perfume, pp.referencia, pp.destacado, pp.prioridad,
           ppt.id, ppt.tienda_id, t.nombre,
           ppt.precio, ppt.comentario, ppt.disponibilidad, ppt.modalidad, ppt.es_tester,
           ppt.created_at
    from por_probar_tienda ppt
    join por_probar pp on pp.id = ppt.por_probar_id
    join tiendas t on t.id = ppt.tienda_id
    order by t.nombre, pp.prioridad desc nulls last, pp.nombre_perfume;
end;
$$;

create or replace function public.toggle_destacado(p_token uuid, p_por_probar_id uuid, p_destacado boolean)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  update por_probar set destacado = p_destacado where id = p_por_probar_id;
end;
$$;

-- Cambia la tienda de una fila puntual cuando el usuario SABE dónde
-- reapareció el perfume (a diferencia de "Sin stock", que es para cuando
-- no sabe dónde está). Mantiene precio/comentario/modalidad; resetea
-- disponibilidad porque se asume que hay stock en la tienda nueva.
create or replace function public.cambiar_tienda_por_probar(p_token uuid, p_por_probar_tienda_id uuid, p_tienda_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_por_probar_id uuid;
begin
  perform check_token(p_token);
  select por_probar_id into v_por_probar_id from por_probar_tienda where id = p_por_probar_tienda_id;
  if v_por_probar_id is null then
    raise exception 'No se encontró el registro';
  end if;

  if exists (
    select 1 from por_probar_tienda
    where por_probar_id = v_por_probar_id and tienda_id = p_tienda_id and id <> p_por_probar_tienda_id
  ) then
    raise exception 'Este perfume ya está listado en la tienda elegida';
  end if;

  update por_probar_tienda
    set tienda_id = p_tienda_id, disponibilidad = 'con_probador'
    where id = p_por_probar_tienda_id;
end;
$$;

create or replace function public.obtener_contadores(p_token uuid)
returns table (por_probar_count int, coleccion_count int, lista_negra_count int)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select
      (select count(*)::int from por_probar),
      (select count(*)::int from coleccion),
      (select count(*)::int from lista_negra);
end;
$$;

drop function if exists public.crear_por_probar(uuid, text, text, uuid, numeric, text, text, text);
create or replace function public.crear_por_probar(
  p_token uuid, p_nombre text, p_referencia text, p_tienda_id uuid,
  p_precio numeric, p_comentario text, p_disponibilidad text, p_modalidad text,
  p_prioridad numeric default null, p_es_tester boolean default false
)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_id uuid;
begin
  perform check_token(p_token);
  insert into por_probar (nombre_perfume, referencia, prioridad)
    values (trim(p_nombre), nullif(trim(p_referencia), ''), p_prioridad)
    returning id into v_id;
  insert into por_probar_tienda (por_probar_id, tienda_id, precio, comentario, disponibilidad, modalidad, es_tester)
    values (v_id, p_tienda_id, p_precio, p_comentario,
            coalesce(p_disponibilidad, 'con_probador'), coalesce(p_modalidad, 'comprar_aqui'), coalesce(p_es_tester, false));
  return v_id;
end;
$$;

-- El comentario es del perfume, no de la tienda: la fila nueva lo recibe
-- (el cliente lo precarga desde las filas existentes) y, si el usuario lo
-- editó al agregar la tienda (p_sincronizar_comentario), se aplica también a
-- todas las demás filas del perfume. Si no lo editó, las otras filas quedan
-- como estaban (no se pisan comentarios viejos que todavía no se unificaron).
drop function if exists public.agregar_tienda_a_por_probar(uuid, uuid, uuid, numeric, text, text, text);
drop function if exists public.agregar_tienda_a_por_probar(uuid, uuid, uuid, numeric, text, text, text, boolean);
create or replace function public.agregar_tienda_a_por_probar(
  p_token uuid, p_por_probar_id uuid, p_tienda_id uuid,
  p_precio numeric, p_comentario text, p_disponibilidad text, p_modalidad text,
  p_es_tester boolean default false, p_sincronizar_comentario boolean default false
)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_id uuid;
begin
  perform check_token(p_token);
  insert into por_probar_tienda (por_probar_id, tienda_id, precio, comentario, disponibilidad, modalidad, es_tester)
    values (p_por_probar_id, p_tienda_id, p_precio, p_comentario,
            coalesce(p_disponibilidad, 'con_probador'), coalesce(p_modalidad, 'comprar_aqui'), coalesce(p_es_tester, false))
    returning id into v_id;

  if coalesce(p_sincronizar_comentario, false) then
    update por_probar_tienda set comentario = p_comentario where por_probar_id = p_por_probar_id;
  end if;
  return v_id;
end;
$$;

-- Registra que esta tienda ya se descartó para el perfume (por nombre) y
-- devuelve lo que había antes para esa pareja (o null), para poder dejar el
-- historial exactamente como estaba si después se hace "Deshacer". Interna:
-- solo la llaman otras funciones security definer.
create or replace function public.registrar_tienda_descartada(p_nombre text, p_tienda_id uuid, p_motivo text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_anterior jsonb;
begin
  select jsonb_build_object('motivo', td.motivo, 'fecha', td.fecha) into v_anterior
    from tiendas_descartadas td
    where lower(trim(td.nombre_perfume)) = lower(trim(p_nombre)) and td.tienda_id = p_tienda_id
    order by td.created_at desc limit 1;
  delete from tiendas_descartadas
    where lower(trim(nombre_perfume)) = lower(trim(p_nombre)) and tienda_id = p_tienda_id;
  insert into tiendas_descartadas (nombre_perfume, tienda_id, motivo, fecha)
    values (p_nombre, p_tienda_id, p_motivo, current_date);
  return v_anterior;
end;
$$;

-- Inversa de la anterior (para "Deshacer"): borra el descarte registrado y,
-- si había uno antes, lo vuelve a dejar tal cual. Interna.
create or replace function public.restaurar_tienda_descartada(p_nombre text, p_tienda_id uuid, p_anterior jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  delete from tiendas_descartadas
    where lower(trim(nombre_perfume)) = lower(trim(p_nombre)) and tienda_id = p_tienda_id;
  if p_anterior is not null and jsonb_typeof(p_anterior) = 'object' then
    insert into tiendas_descartadas (nombre_perfume, tienda_id, motivo, fecha)
      values (p_nombre, p_tienda_id, p_anterior->>'motivo', (p_anterior->>'fecha')::date);
  end if;
end;
$$;

-- Había stock pero no se pudo evaluar en ESTA tienda por falta de probador.
-- Actúa solo sobre la fila de esa tienda:
--  * si el perfume tiene otra tienda con probador en Por Probar: solo se
--    marca esa fila como sin_probador (sigue visible con su precio; no se
--    mueve nada ni se registra en tiendas descartadas);
--  * si es la única tienda, o todas las demás ya estaban sin probador: el
--    perfume sale de Por Probar y pasa a pendientes_probar (motivo
--    'sin_probador', con la tienda y el precio de esta fila) y se registra
--    la tienda como descartada.
-- Ambos casos quedan en historial_movimientos para "Deshacer". Devuelve
-- jsonb { modo: 'fila' | 'perfume', historial_id, tienda, restantes[] }.
-- drop porque cambia el tipo de retorno (antes void).
drop function if exists public.marcar_sin_probador(uuid, uuid);
create or replace function public.marcar_sin_probador(p_token uuid, p_por_probar_tienda_id uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_ppt por_probar_tienda;
  v_pp por_probar;
  v_tienda_nombre text;
  v_restantes text[];
  v_con_probador int;
  v_anterior jsonb;
  v_pend_id uuid;
  v_hist_id uuid;
begin
  perform check_token(p_token);

  select * into v_ppt from por_probar_tienda where id = p_por_probar_tienda_id;
  if v_ppt.id is null then
    raise exception 'No se encontró el registro';
  end if;
  select * into v_pp from por_probar where id = v_ppt.por_probar_id;
  select nombre into v_tienda_nombre from tiendas where id = v_ppt.tienda_id;

  select coalesce(array_agg(t.nombre order by t.nombre), '{}'::text[]),
         count(*) filter (where o.disponibilidad = 'con_probador')
    into v_restantes, v_con_probador
    from por_probar_tienda o join tiendas t on t.id = o.tienda_id
    where o.por_probar_id = v_ppt.por_probar_id and o.id <> v_ppt.id;

  if v_con_probador > 0 then
    insert into historial_movimientos (tipo, snapshot, destino_id)
      values ('sin_probador_fila', jsonb_build_object(
        'por_probar', jsonb_build_object('nombre_perfume', v_pp.nombre_perfume),
        'tienda_id', v_ppt.tienda_id,
        'tienda_nombre', v_tienda_nombre,
        'disponibilidad_anterior', v_ppt.disponibilidad
      ), v_ppt.id)
      returning id into v_hist_id;
    update por_probar_tienda set disponibilidad = 'sin_probador' where id = v_ppt.id;
    return jsonb_build_object('modo', 'fila', 'historial_id', v_hist_id,
                              'tienda', v_tienda_nombre, 'restantes', to_jsonb(v_restantes));
  end if;

  v_anterior := registrar_tienda_descartada(v_pp.nombre_perfume, v_ppt.tienda_id, 'sin_probador');
  insert into pendientes_probar (nombre_perfume, referencia, comentario, tienda_agotado_id, fecha, motivo, precio)
    values (v_pp.nombre_perfume, v_pp.referencia, v_ppt.comentario, v_ppt.tienda_id, current_date, 'sin_probador', v_ppt.precio)
    returning id into v_pend_id;
  insert into historial_movimientos (tipo, snapshot, destino_id)
    values ('sin_probador_total',
            armar_snapshot_por_probar(v_ppt.por_probar_id)
              || jsonb_build_object('tienda_id', v_ppt.tienda_id, 'tienda_nombre', v_tienda_nombre,
                                    'descartada_anterior', v_anterior),
            v_pend_id)
    returning id into v_hist_id;
  delete from por_probar where id = v_ppt.por_probar_id;
  return jsonb_build_object('modo', 'perfume', 'historial_id', v_hist_id,
                            'tienda', v_tienda_nombre, 'restantes', '[]'::jsonb);
end;
$$;

-- Arma el snapshot de un perfume (fila por_probar + TODAS sus filas de
-- por_probar_tienda, no solo la que gatilló la acción) para historial_movimientos.
create or replace function public.armar_snapshot_por_probar(p_por_probar_id uuid)
returns jsonb
language sql security definer set search_path = public
as $$
  select jsonb_build_object(
    'por_probar', (
      select jsonb_build_object('nombre_perfume', pp.nombre_perfume, 'referencia', pp.referencia,
        'destacado', pp.destacado, 'prioridad', pp.prioridad)
      from por_probar pp where pp.id = p_por_probar_id
    ),
    'tiendas', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'tienda_id', ppt.tienda_id, 'precio', ppt.precio, 'comentario', ppt.comentario,
        'disponibilidad', ppt.disponibilidad, 'modalidad', ppt.modalidad, 'es_tester', ppt.es_tester
      )), '[]'::jsonb)
      from por_probar_tienda ppt where ppt.por_probar_id = p_por_probar_id
    )
  );
$$;

-- "Me gustó": mueve el perfume completo (todas sus tiendas) a Colección o
-- a Pendientes de Compra según la modalidad de la tarjeta que gatilló la
-- acción. Guarda un snapshot en historial_movimientos y retorna su id para
-- que el frontend pueda ofrecer "Deshacer".
drop function if exists public.me_gusto(uuid, uuid, numeric);
drop function if exists public.me_gusto(uuid, uuid, numeric, text);
create or replace function public.me_gusto(
  p_token uuid, p_por_probar_tienda_id uuid, p_precio_final numeric, p_donde_comprar text default null,
  p_donde_comprar_tienda_id uuid default null
)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_por_probar_id uuid;
  v_tienda_id uuid;
  v_modalidad text;
  v_nombre text;
  v_referencia text;
  v_comentario text;
  v_es_tester boolean;
  v_destino_id uuid;
  v_historial_id uuid;
  v_snapshot jsonb;
  v_precios jsonb;
  v_precio_registrado numeric;
begin
  perform check_token(p_token);

  select ppt.por_probar_id, ppt.tienda_id, ppt.modalidad, pp.nombre_perfume, pp.referencia, ppt.comentario, ppt.es_tester
    into v_por_probar_id, v_tienda_id, v_modalidad, v_nombre, v_referencia, v_comentario, v_es_tester
  from por_probar_tienda ppt
  join por_probar pp on pp.id = ppt.por_probar_id
  where ppt.id = p_por_probar_tienda_id;

  if v_por_probar_id is null then
    raise exception 'No se encontró el registro';
  end if;

  v_snapshot := armar_snapshot_por_probar(v_por_probar_id);

  if v_modalidad = 'comprar_aqui' then
    insert into coleccion (nombre_perfume, referencia, comentario, tienda_compra_id, precio, fecha_compra)
      values (v_nombre, v_referencia, v_comentario, v_tienda_id, p_precio_final, current_date)
      returning id into v_destino_id;
    insert into historial_movimientos (tipo, snapshot, destino_id)
      values ('compra', v_snapshot, v_destino_id) returning id into v_historial_id;
  else
    -- Se conservan los precios que tenía en cada tienda (solo las que tenían precio).
    select coalesce(jsonb_agg(jsonb_build_object('tienda_id', t.id, 'tienda', t.nombre, 'precio', ppt.precio) order by t.nombre), '[]'::jsonb)
      into v_precios
      from por_probar_tienda ppt join tiendas t on t.id = ppt.tienda_id
      where ppt.por_probar_id = v_por_probar_id and ppt.precio is not null;
    -- Si ya eligió dónde comprarlo y ahí tenía precio, ese es el precio registrado inicial.
    select (e->>'precio')::numeric into v_precio_registrado
      from jsonb_array_elements(v_precios) e
      where p_donde_comprar_tienda_id is not null and (e->>'tienda_id')::uuid = p_donde_comprar_tienda_id
      limit 1;

    insert into pendientes_compra (nombre_perfume, referencia, comentario, tienda_probada_id, fecha_prueba, donde_comprar, donde_comprar_tienda_id, es_tester, precios_tiendas, precio_registrado)
      values (v_nombre, v_referencia, v_comentario, v_tienda_id, current_date, nullif(trim(coalesce(p_donde_comprar, '')), ''), p_donde_comprar_tienda_id, coalesce(v_es_tester, false),
              nullif(v_precios, '[]'::jsonb), v_precio_registrado)
      returning id into v_destino_id;
    insert into historial_movimientos (tipo, snapshot, destino_id)
      values ('pendiente_compra', v_snapshot, v_destino_id) returning id into v_historial_id;
  end if;

  delete from por_probar where id = v_por_probar_id;
  return v_historial_id;
end;
$$;

drop function if exists public.no_me_gusto(uuid, uuid, text);
create or replace function public.no_me_gusto(p_token uuid, p_por_probar_tienda_id uuid, p_motivo text)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_por_probar_id uuid;
  v_tienda_id uuid;
  v_nombre text;
  v_referencia text;
  v_comentario text;
  v_destino_id uuid;
  v_historial_id uuid;
  v_snapshot jsonb;
begin
  perform check_token(p_token);

  select ppt.por_probar_id, ppt.tienda_id, pp.nombre_perfume, pp.referencia, ppt.comentario
    into v_por_probar_id, v_tienda_id, v_nombre, v_referencia, v_comentario
  from por_probar_tienda ppt
  join por_probar pp on pp.id = ppt.por_probar_id
  where ppt.id = p_por_probar_tienda_id;

  if v_por_probar_id is null then
    raise exception 'No se encontró el registro';
  end if;

  if p_motivo is null or trim(p_motivo) = '' then
    raise exception 'El motivo es obligatorio';
  end if;

  v_snapshot := armar_snapshot_por_probar(v_por_probar_id);

  insert into lista_negra (nombre_perfume, referencia, motivo, tienda_probada_id, comentario, fecha)
    values (v_nombre, v_referencia, trim(p_motivo), v_tienda_id, v_comentario, current_date)
    returning id into v_destino_id;

  insert into historial_movimientos (tipo, snapshot, destino_id)
    values ('rechazo', v_snapshot, v_destino_id) returning id into v_historial_id;

  delete from por_probar where id = v_por_probar_id;
  return v_historial_id;
end;
$$;

-- Deshace un me_gusto/no_me_gusto dentro de las 48h siguientes: recrea el
-- perfume en por_probar/por_probar_tienda desde el snapshot y borra la
-- fila que se había creado en coleccion/lista_negra/pendientes_compra.
create or replace function public.deshacer_movimiento(p_token uuid, p_historial_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_hist historial_movimientos;
  v_snapshot jsonb;
  v_tienda jsonb;
  v_new_id uuid;
  v_pp_id uuid;
  v_fila jsonb;
begin
  perform check_token(p_token);

  select * into v_hist from historial_movimientos where id = p_historial_id;
  if v_hist.id is null then
    raise exception 'No se encontró el movimiento';
  end if;
  if v_hist.revertido then
    raise exception 'Este movimiento ya fue revertido';
  end if;
  if v_hist.creado_en < now() - interval '48 hours' then
    raise exception 'Ya pasaron más de 48 horas, no se puede deshacer';
  end if;

  v_snapshot := v_hist.snapshot;

  if v_hist.tipo = 'sin_probador_fila' then
    -- Solo se había cambiado la disponibilidad de una fila: se deja como estaba.
    -- Si el perfume se recreó mientras tanto (p. ej. al deshacer un movimiento
    -- posterior), la fila ya no tiene el mismo id: se la busca por nombre + tienda.
    update por_probar_tienda
      set disponibilidad = coalesce(nullif(v_snapshot->>'disponibilidad_anterior', ''), 'con_probador')
      where id = v_hist.destino_id;
    if not found then
      update por_probar_tienda ppt
        set disponibilidad = coalesce(nullif(v_snapshot->>'disponibilidad_anterior', ''), 'con_probador')
        from por_probar pp
        where pp.id = ppt.por_probar_id
          and lower(trim(pp.nombre_perfume)) = lower(trim(v_snapshot->'por_probar'->>'nombre_perfume'))
          and ppt.tienda_id = (v_snapshot->>'tienda_id')::uuid;
      if not found then
        raise exception 'Ese perfume ya no está listado en esa tienda, no se puede deshacer';
      end if;
    end if;

  elsif v_hist.tipo = 'pendiente_a_coleccion' then
    -- "Ya lo compré": se borra la fila de Colección creada y se restaura el
    -- Pendiente de Compra tal cual estaba (mismo id, precio registrado, etc.).
    -- No se crea nada en Por Probar.
    if not exists (select 1 from coleccion where id = v_hist.destino_id) then
      raise exception 'Esa compra ya no está en Colección, no se puede deshacer';
    end if;
    if exists (select 1 from pendientes_compra where id = (v_snapshot->'pendiente'->>'id')::uuid) then
      raise exception 'Ese pendiente de compra ya existe, no se puede deshacer';
    end if;
    delete from coleccion where id = v_hist.destino_id;
    insert into pendientes_compra
      select * from jsonb_populate_record(null::pendientes_compra, v_snapshot->'pendiente');

  elsif v_hist.tipo = 'sin_stock_fila' then
    -- Se había borrado solo la fila de una tienda: se vuelve a poner, con su
    -- precio y comentario, en el perfume que sigue en Por Probar (o, si ese
    -- perfume ya salió de Por Probar, se recrea).
    v_fila := v_snapshot->'fila';
    select id into v_pp_id from por_probar where id = v_hist.destino_id;
    if v_pp_id is null then
      -- puede haberse recreado con otro id (al deshacer un movimiento posterior)
      select id into v_pp_id from por_probar
        where lower(trim(nombre_perfume)) = lower(trim(v_snapshot->'por_probar'->>'nombre_perfume'))
        order by created_at limit 1;
    end if;
    if v_pp_id is null then
      insert into por_probar (nombre_perfume, referencia, destacado, prioridad)
        values (
          v_snapshot->'por_probar'->>'nombre_perfume',
          nullif(v_snapshot->'por_probar'->>'referencia', ''),
          coalesce((v_snapshot->'por_probar'->>'destacado')::boolean, false),
          nullif(v_snapshot->'por_probar'->>'prioridad', '')::numeric
        )
        returning id into v_pp_id;
    end if;
    if exists (select 1 from por_probar_tienda
               where por_probar_id = v_pp_id and tienda_id = (v_fila->>'tienda_id')::uuid) then
      raise exception 'Ese perfume ya volvió a estar listado en esa tienda, no se puede deshacer';
    end if;
    insert into por_probar_tienda (por_probar_id, tienda_id, precio, comentario, disponibilidad, modalidad, es_tester)
      values (
        v_pp_id,
        (v_fila->>'tienda_id')::uuid,
        nullif(v_fila->>'precio', '')::numeric,
        nullif(v_fila->>'comentario', ''),
        coalesce(nullif(v_fila->>'disponibilidad', ''), 'con_probador'),
        coalesce(nullif(v_fila->>'modalidad', ''), 'comprar_aqui'),
        coalesce((v_fila->>'es_tester')::boolean, false)
      );
    perform restaurar_tienda_descartada(
      v_snapshot->'por_probar'->>'nombre_perfume', (v_fila->>'tienda_id')::uuid, v_snapshot->'descartada_anterior');

  else
    -- Si este "Me gustó" dejó el perfume en Pendientes de Compra y después se
    -- registró "Ya lo compré", primero hay que deshacer la compra: si no, se
    -- recrearía el perfume en Por Probar dejándolo también en Colección.
    if v_hist.tipo = 'pendiente_compra'
       and not exists (select 1 from pendientes_compra where id = v_hist.destino_id)
       and exists (select 1 from historial_movimientos h2
                   where h2.tipo = 'pendiente_a_coleccion' and not h2.revertido
                     and h2.snapshot->'pendiente'->>'id' = v_hist.destino_id::text) then
      raise exception 'Este perfume ya se compró: primero deshaz "Ya lo compré"';
    end if;

    -- El perfume completo salió de Por Probar (Colección, Lista Negra,
    -- Pendientes de Compra, Sin Stock o Sin Probador): se recrea con todas sus
    -- tiendas y se borra lo que se había creado en el destino.
    if v_hist.tipo in ('sin_stock_total', 'sin_probador_total')
       and not exists (select 1 from pendientes_probar where id = v_hist.destino_id) then
      raise exception 'Ese perfume ya salió de esa sección, no se puede deshacer';
    end if;

    insert into por_probar (nombre_perfume, referencia, destacado, prioridad)
      values (
        v_snapshot->'por_probar'->>'nombre_perfume',
        nullif(v_snapshot->'por_probar'->>'referencia', ''),
        coalesce((v_snapshot->'por_probar'->>'destacado')::boolean, false),
        nullif(v_snapshot->'por_probar'->>'prioridad', '')::numeric
      )
      returning id into v_new_id;

    for v_tienda in select * from jsonb_array_elements(v_snapshot->'tiendas') loop
      insert into por_probar_tienda (por_probar_id, tienda_id, precio, comentario, disponibilidad, modalidad, es_tester)
        values (
          v_new_id,
          (v_tienda->>'tienda_id')::uuid,
          nullif(v_tienda->>'precio', '')::numeric,
          nullif(v_tienda->>'comentario', ''),
          coalesce(nullif(v_tienda->>'disponibilidad', ''), 'con_probador'),
          coalesce(nullif(v_tienda->>'modalidad', ''), 'comprar_aqui'),
          coalesce((v_tienda->>'es_tester')::boolean, false)
        );
    end loop;

    if v_hist.tipo = 'rechazo' then
      delete from lista_negra where id = v_hist.destino_id;
    elsif v_hist.tipo = 'compra' then
      delete from coleccion where id = v_hist.destino_id;
    elsif v_hist.tipo = 'pendiente_compra' then
      delete from pendientes_compra where id = v_hist.destino_id;
    elsif v_hist.tipo in ('sin_stock_total', 'sin_probador_total') then
      delete from pendientes_probar where id = v_hist.destino_id;
      perform restaurar_tienda_descartada(
        v_snapshot->'por_probar'->>'nombre_perfume', (v_snapshot->>'tienda_id')::uuid, v_snapshot->'descartada_anterior');
    end if;
  end if;

  update historial_movimientos set revertido = true where id = p_historial_id;
end;
$$;

-- drop porque cambia la forma de la tabla retornada (se agregó "tienda_nombre",
-- para distinguir en la lista de qué tienda se trató "Sin stock"/"Sin probador")
drop function if exists public.listar_movimientos_recientes(uuid);
create or replace function public.listar_movimientos_recientes(p_token uuid)
returns table (id uuid, tipo text, nombre_perfume text, creado_en timestamptz, tienda_nombre text)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select hm.id, hm.tipo, hm.snapshot->'por_probar'->>'nombre_perfume', hm.creado_en, hm.snapshot->>'tienda_nombre'
    from historial_movimientos hm
    where hm.revertido = false
      and hm.creado_en > now() - interval '48 hours'
    order by hm.creado_en desc;
end;
$$;

-- Edita nombre/referencia (compartidos por el perfume en todas sus tiendas)
-- y precio/comentario/disponibilidad/modalidad (propios de esta tienda).
drop function if exists public.editar_por_probar(uuid, uuid, text, text, numeric, text, text, text);
create or replace function public.editar_por_probar(
  p_token uuid, p_por_probar_tienda_id uuid,
  p_nombre_perfume text, p_referencia text,
  p_precio numeric, p_comentario text, p_disponibilidad text, p_modalidad text,
  p_prioridad numeric default null, p_es_tester boolean default false
)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_por_probar_id uuid;
  v_comentario_anterior text;
begin
  perform check_token(p_token);
  select por_probar_id, comentario into v_por_probar_id, v_comentario_anterior
    from por_probar_tienda where id = p_por_probar_tienda_id;
  if v_por_probar_id is null then
    raise exception 'No se encontró el registro';
  end if;

  update por_probar
    set nombre_perfume = trim(p_nombre_perfume), referencia = nullif(trim(p_referencia), ''),
        prioridad = p_prioridad
    where id = v_por_probar_id;

  update por_probar_tienda
    set precio = p_precio, comentario = p_comentario,
        disponibilidad = coalesce(p_disponibilidad, disponibilidad),
        modalidad = coalesce(p_modalidad, modalidad),
        es_tester = coalesce(p_es_tester, false)
    where id = p_por_probar_tienda_id;

  -- El comentario es del perfume, no de la tienda: si el usuario lo cambió,
  -- se aplica a todas las filas del perfume en esta misma transacción. Si
  -- solo cambió precio/disponibilidad/etc., las otras filas no se tocan
  -- (así no se pisan comentarios viejos que todavía no se unificaron).
  if coalesce(replace(p_comentario, E'\r\n', E'\n'), '') is distinct from coalesce(replace(v_comentario_anterior, E'\r\n', E'\n'), '') then
    update por_probar_tienda set comentario = p_comentario where por_probar_id = v_por_probar_id;
  end if;
end;
$$;

-- Quita el perfume de ESTA tienda puntual (no lo mueve a colección ni a
-- lista negra). Si era la única tienda donde estaba listado, borra
-- también el registro huérfano de por_probar.
create or replace function public.eliminar_por_probar_tienda(p_token uuid, p_por_probar_tienda_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_por_probar_id uuid;
begin
  perform check_token(p_token);
  select por_probar_id into v_por_probar_id from por_probar_tienda where id = p_por_probar_tienda_id;
  if v_por_probar_id is null then
    raise exception 'No se encontró el registro';
  end if;

  delete from por_probar_tienda where id = p_por_probar_tienda_id;

  if not exists (select 1 from por_probar_tienda where por_probar_id = v_por_probar_id) then
    delete from por_probar where id = v_por_probar_id;
  end if;
end;
$$;

-- Sin stock en ninguna tienda por ahora: saca el perfume de TODAS las
-- tiendas donde estaba listado y lo guarda en pendientes_probar para
-- revisar más adelante si volvió a aparecer.
-- "Sin stock" en ESTA tienda. Actúa solo sobre la fila de esa tienda:
--  * si el perfume está en otras tiendas de Por Probar: se borra solo esa
--    fila y la tienda queda registrada como descartada (sin stock); el
--    perfume sigue en las otras con su precio y su comentario;
--  * si era la única tienda: el perfume sale de Por Probar y pasa a
--    pendientes_probar (con su precio, comentario y referencia; el historial
--    de tiendas descartadas ya está asociado al nombre).
-- Ambos casos quedan en historial_movimientos para "Deshacer". Devuelve
-- jsonb { modo: 'fila' | 'perfume', historial_id, tienda, restantes[] }.
-- drop porque cambia el tipo de retorno (antes void).
drop function if exists public.marcar_agotado(uuid, uuid);
create or replace function public.marcar_agotado(p_token uuid, p_por_probar_tienda_id uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_ppt por_probar_tienda;
  v_pp por_probar;
  v_tienda_nombre text;
  v_restantes text[];
  v_anterior jsonb;
  v_pend_id uuid;
  v_hist_id uuid;
begin
  perform check_token(p_token);

  select * into v_ppt from por_probar_tienda where id = p_por_probar_tienda_id;
  if v_ppt.id is null then
    raise exception 'No se encontró el registro';
  end if;
  select * into v_pp from por_probar where id = v_ppt.por_probar_id;
  select nombre into v_tienda_nombre from tiendas where id = v_ppt.tienda_id;

  select coalesce(array_agg(t.nombre order by t.nombre), '{}'::text[])
    into v_restantes
    from por_probar_tienda o join tiendas t on t.id = o.tienda_id
    where o.por_probar_id = v_ppt.por_probar_id and o.id <> v_ppt.id;

  if cardinality(v_restantes) > 0 then
    v_anterior := registrar_tienda_descartada(v_pp.nombre_perfume, v_ppt.tienda_id, 'sin_stock');
    insert into historial_movimientos (tipo, snapshot, destino_id)
      values ('sin_stock_fila', jsonb_build_object(
        'por_probar', jsonb_build_object('nombre_perfume', v_pp.nombre_perfume, 'referencia', v_pp.referencia,
                                         'destacado', v_pp.destacado, 'prioridad', v_pp.prioridad),
        'fila', jsonb_build_object('tienda_id', v_ppt.tienda_id, 'precio', v_ppt.precio, 'comentario', v_ppt.comentario,
                                   'disponibilidad', v_ppt.disponibilidad, 'modalidad', v_ppt.modalidad,
                                   'es_tester', v_ppt.es_tester),
        'tienda_nombre', v_tienda_nombre,
        'descartada_anterior', v_anterior
      ), v_ppt.por_probar_id)
      returning id into v_hist_id;
    delete from por_probar_tienda where id = v_ppt.id;
    return jsonb_build_object('modo', 'fila', 'historial_id', v_hist_id,
                              'tienda', v_tienda_nombre, 'restantes', to_jsonb(v_restantes));
  end if;

  v_anterior := registrar_tienda_descartada(v_pp.nombre_perfume, v_ppt.tienda_id, 'sin_stock');
  insert into pendientes_probar (nombre_perfume, referencia, comentario, tienda_agotado_id, fecha, precio)
    values (v_pp.nombre_perfume, v_pp.referencia, v_ppt.comentario, v_ppt.tienda_id, current_date, v_ppt.precio)
    returning id into v_pend_id;
  insert into historial_movimientos (tipo, snapshot, destino_id)
    values ('sin_stock_total',
            armar_snapshot_por_probar(v_ppt.por_probar_id)
              || jsonb_build_object('tienda_id', v_ppt.tienda_id, 'tienda_nombre', v_tienda_nombre,
                                    'descartada_anterior', v_anterior),
            v_pend_id)
    returning id into v_hist_id;
  delete from por_probar where id = v_ppt.por_probar_id;
  return jsonb_build_object('modo', 'perfume', 'historial_id', v_hist_id,
                            'tienda', v_tienda_nombre, 'restantes', '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------
-- 6. PENDIENTES DE COMPRA
-- ---------------------------------------------------------------------

-- drop porque cambia la forma de la tabla retornada (se agregaron
-- "donde_comprar", "donde_comprar_tienda_id"/"donde_comprar_tienda_nombre",
-- "es_tester" y "precio_registrado"/"precios_tiendas")
drop function if exists public.listar_pendientes_compra(uuid);
create or replace function public.listar_pendientes_compra(p_token uuid)
returns table (
  id uuid, nombre_perfume text, referencia text, comentario text,
  tienda_probada_id uuid, tienda_nombre text, fecha_prueba date, donde_comprar text,
  donde_comprar_tienda_id uuid, donde_comprar_tienda_nombre text, es_tester boolean,
  precio_registrado numeric, precios_tiendas jsonb
)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select pc.id, pc.nombre_perfume, pc.referencia, pc.comentario,
           pc.tienda_probada_id, t.nombre, pc.fecha_prueba, pc.donde_comprar,
           pc.donde_comprar_tienda_id, tc.nombre, pc.es_tester,
           pc.precio_registrado, pc.precios_tiendas
    from pendientes_compra pc
    left join tiendas t on t.id = pc.tienda_probada_id
    left join tiendas tc on tc.id = pc.donde_comprar_tienda_id
    order by pc.fecha_prueba desc;
end;
$$;

-- Edita nombre/referencia/comentario y dónde se piensa comprar: tienda del
-- catálogo (donde_comprar_tienda_id) y/o texto libre (donde_comprar, para
-- "Online", "Otro", etc.) — independiente de tienda_probada_id, que es la
-- tienda donde el perfume era "solo probar" (no la de compra).
-- p_actualizar_precio (por defecto false) hace que el precio registrado solo
-- se toque cuando el cliente lo manda explícitamente: así la app anterior en
-- caché (que no conoce ese campo) no lo borra al editar otras cosas.
drop function if exists public.editar_pendiente_compra(uuid, uuid, text, text, text, text);
drop function if exists public.editar_pendiente_compra(uuid, uuid, text, text, text, text, uuid);
create or replace function public.editar_pendiente_compra(
  p_token uuid, p_pendiente_id uuid, p_nombre_perfume text, p_referencia text,
  p_comentario text, p_donde_comprar text, p_donde_comprar_tienda_id uuid default null,
  p_precio_registrado numeric default null, p_actualizar_precio boolean default false
)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  update pendientes_compra
    set nombre_perfume = trim(p_nombre_perfume),
        referencia = nullif(trim(p_referencia), ''),
        comentario = p_comentario,
        donde_comprar = nullif(trim(coalesce(p_donde_comprar, '')), ''),
        donde_comprar_tienda_id = p_donde_comprar_tienda_id,
        precio_registrado = case when coalesce(p_actualizar_precio, false) then p_precio_registrado else precio_registrado end
    where id = p_pendiente_id;
end;
$$;

-- Elimina definitivamente (ej. decidió que ya no lo quiere comprar).
create or replace function public.eliminar_pendiente_compra(p_token uuid, p_pendiente_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  delete from pendientes_compra where id = p_pendiente_id;
end;
$$;

-- Registra el movimiento (tipo 'pendiente_a_coleccion') con el pendiente completo
-- en el snapshot, para que "Deshacer" lo restaure exactamente; devuelve el id del
-- movimiento. drop porque cambia el tipo de retorno (antes void).
drop function if exists public.ya_lo_compre(uuid, uuid, uuid, text, numeric);
create or replace function public.ya_lo_compre(
  p_token uuid, p_pendiente_id uuid, p_tienda_compra_id uuid, p_canal_compra text, p_precio numeric
)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_row pendientes_compra;
  v_coleccion_id uuid;
  v_historial_id uuid;
begin
  perform check_token(p_token);
  select * into v_row from pendientes_compra where id = p_pendiente_id;
  if v_row.id is null then
    raise exception 'No se encontró el pendiente';
  end if;

  insert into coleccion (nombre_perfume, referencia, comentario, tienda_compra_id, canal_compra, precio, fecha_compra)
    values (v_row.nombre_perfume, v_row.referencia, v_row.comentario,
            p_tienda_compra_id, nullif(trim(p_canal_compra), ''), p_precio, current_date)
    returning id into v_coleccion_id;

  insert into historial_movimientos (tipo, snapshot, destino_id)
    values ('pendiente_a_coleccion',
            jsonb_build_object('por_probar', jsonb_build_object('nombre_perfume', v_row.nombre_perfume),
                               'pendiente', to_jsonb(v_row)),
            v_coleccion_id)
    returning id into v_historial_id;

  delete from pendientes_compra where id = p_pendiente_id;
  return v_historial_id;
end;
$$;

-- drop porque cambia la forma de la tabla retornada (se agregó "motivo" y
-- "precio", este último para que no se pierda al salir de "Por Probar")
drop function if exists public.listar_pendientes_probar(uuid);
create or replace function public.listar_pendientes_probar(p_token uuid)
returns table (
  id uuid, nombre_perfume text, referencia text, comentario text,
  tienda_agotado_id uuid, tienda_nombre text, fecha date, motivo text, precio numeric
)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select pp.id, pp.nombre_perfume, pp.referencia, pp.comentario,
           pp.tienda_agotado_id, t.nombre, pp.fecha, pp.motivo, pp.precio
    from pendientes_probar pp
    left join tiendas t on t.id = pp.tienda_agotado_id
    order by pp.fecha desc;
end;
$$;

-- Historial de tiendas ya descartadas para un perfume (por nombre), para
-- que el cliente pueda marcar/evitar esas tiendas al reasignarlo.
create or replace function public.listar_tiendas_descartadas(p_token uuid, p_nombre_perfume text)
returns table (tienda_id uuid, tienda_nombre text, motivo text, fecha date)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select td.tienda_id, t.nombre, td.motivo, td.fecha
    from tiendas_descartadas td
    join tiendas t on t.id = td.tienda_id
    where lower(trim(td.nombre_perfume)) = lower(trim(p_nombre_perfume))
    order by td.fecha desc;
end;
$$;

-- El perfume volvió a aparecer: lo reingresa a "por probar" en la tienda
-- indicada y borra el pendiente.
create or replace function public.volver_a_por_probar(
  p_token uuid, p_pendiente_probar_id uuid, p_tienda_id uuid,
  p_precio numeric, p_comentario text, p_disponibilidad text, p_modalidad text
)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_row pendientes_probar;
  v_id uuid;
begin
  perform check_token(p_token);
  select * into v_row from pendientes_probar where id = p_pendiente_probar_id;
  if v_row.id is null then
    raise exception 'No se encontró el pendiente';
  end if;

  insert into por_probar (nombre_perfume, referencia)
    values (v_row.nombre_perfume, v_row.referencia)
    returning id into v_id;

  insert into por_probar_tienda (por_probar_id, tienda_id, precio, comentario, disponibilidad, modalidad)
    values (v_id, p_tienda_id, p_precio,
            coalesce(nullif(p_comentario, ''), v_row.comentario),
            coalesce(p_disponibilidad, 'con_probador'),
            coalesce(p_modalidad, 'comprar_aqui'));

  delete from pendientes_probar where id = p_pendiente_probar_id;
end;
$$;

-- Edita nombre/referencia/comentario (pueden cambiar mientras el perfume
-- espera a que vuelva a haber stock en algún lado).
create or replace function public.editar_pendiente_probar(
  p_token uuid, p_pendiente_probar_id uuid,
  p_nombre_perfume text, p_referencia text, p_comentario text
)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  update pendientes_probar
    set nombre_perfume = trim(p_nombre_perfume),
        referencia = nullif(trim(coalesce(p_referencia, '')), ''),
        comentario = p_comentario
    where id = p_pendiente_probar_id;
end;
$$;

create or replace function public.eliminar_pendiente_probar(p_token uuid, p_pendiente_probar_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  delete from pendientes_probar where id = p_pendiente_probar_id;
end;
$$;

-- Se buscó en varias tiendas / el mercado en general y no aparece en
-- ninguna (a diferencia de "Sin stock", que es solo esta tienda puntual).
-- Pasa de pendientes_probar a agotados.
create or replace function public.marcar_agotado_general(p_token uuid, p_pendiente_probar_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_row pendientes_probar;
begin
  perform check_token(p_token);
  select * into v_row from pendientes_probar where id = p_pendiente_probar_id;
  if v_row.id is null then
    raise exception 'No se encontró el pendiente';
  end if;

  insert into agotados (nombre_perfume, referencia, comentario, fecha)
    values (v_row.nombre_perfume, v_row.referencia, v_row.comentario, current_date);

  delete from pendientes_probar where id = p_pendiente_probar_id;
end;
$$;

create or replace function public.listar_agotados(p_token uuid)
returns table (id uuid, nombre_perfume text, referencia text, comentario text, fecha date)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select a.id, a.nombre_perfume, a.referencia, a.comentario, a.fecha
    from agotados a
    order by a.fecha desc;
end;
$$;

create or replace function public.editar_agotado(
  p_token uuid, p_agotado_id uuid, p_nombre_perfume text, p_referencia text, p_comentario text
)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  update agotados
    set nombre_perfume = trim(p_nombre_perfume),
        referencia = nullif(trim(coalesce(p_referencia, '')), ''),
        comentario = p_comentario
    where id = p_agotado_id;
end;
$$;

-- Decidió revisarlo de nuevo: vuelve a por_probar en la tienda indicada.
create or replace function public.revisar_agotado(
  p_token uuid, p_agotado_id uuid, p_tienda_id uuid,
  p_precio numeric, p_comentario text, p_disponibilidad text, p_modalidad text
)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_row agotados;
  v_id uuid;
begin
  perform check_token(p_token);
  select * into v_row from agotados where id = p_agotado_id;
  if v_row.id is null then
    raise exception 'No se encontró el registro';
  end if;

  insert into por_probar (nombre_perfume, referencia)
    values (v_row.nombre_perfume, v_row.referencia)
    returning id into v_id;

  insert into por_probar_tienda (por_probar_id, tienda_id, precio, comentario, disponibilidad, modalidad)
    values (v_id, p_tienda_id, p_precio,
            coalesce(nullif(p_comentario, ''), v_row.comentario),
            coalesce(p_disponibilidad, 'con_probador'),
            coalesce(p_modalidad, 'comprar_aqui'));

  delete from agotados where id = p_agotado_id;
end;
$$;

create or replace function public.eliminar_agotado(p_token uuid, p_agotado_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  delete from agotados where id = p_agotado_id;
end;
$$;

-- ---------------------------------------------------------------------
-- 6b. REPISAS
-- ---------------------------------------------------------------------

create or replace function public.listar_repisas(p_token uuid)
returns setof repisas
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query select * from repisas order by nombre;
end;
$$;

create or replace function public.crear_repisa(p_token uuid, p_nombre text)
returns repisas
language plpgsql security definer set search_path = public
as $$
declare
  v_row repisas;
begin
  perform check_token(p_token);
  insert into repisas (nombre) values (trim(p_nombre)) returning * into v_row;
  return v_row;
end;
$$;

-- ---------------------------------------------------------------------
-- 7. COLECCIÓN / LISTA NEGRA
--    Colección admite editar (nombre/referencia/comentario/repisa/nota)
--    además de eliminar_de_coleccion (para devoluciones: producto roto/
--    defectuoso, etc, pasadas las 48h en que ya no sirve "Deshacer").
-- ---------------------------------------------------------------------

-- drop porque cambia la forma de la tabla retornada (se agregaron
-- "repisa_id"/"repisa_nombre" y "nota")
drop function if exists public.listar_coleccion(uuid);
create or replace function public.listar_coleccion(p_token uuid)
returns table (
  id uuid, nombre_perfume text, referencia text, comentario text,
  tienda_compra_id uuid, tienda_nombre text, canal_compra text,
  precio numeric, fecha_compra date, repisa_id uuid, repisa_nombre text, nota numeric
)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select c.id, c.nombre_perfume, c.referencia, c.comentario,
           c.tienda_compra_id, t.nombre, c.canal_compra, c.precio, c.fecha_compra,
           c.repisa_id, r.nombre, c.nota
    from coleccion c
    left join tiendas t on t.id = c.tienda_compra_id
    left join repisas r on r.id = c.repisa_id
    order by c.nombre_perfume;
end;
$$;

-- Edita nombre/referencia/comentario/repisa/nota de un perfume ya
-- existente en Colección (primera vez que Colección admite editar algo
-- más que eliminarlo).
create or replace function public.editar_coleccion(
  p_token uuid, p_coleccion_id uuid, p_nombre_perfume text, p_referencia text,
  p_comentario text, p_repisa_id uuid, p_nota numeric
)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  update coleccion
    set nombre_perfume = trim(p_nombre_perfume),
        referencia = nullif(trim(coalesce(p_referencia, '')), ''),
        comentario = p_comentario,
        repisa_id = p_repisa_id,
        nota = p_nota
    where id = p_coleccion_id;
end;
$$;

-- Actualización en lote de repisa y/o nota a partir de la respuesta de
-- una IA externa (ver "Exportar para asignar repisas y notas" en Datos).
-- Cada item puede traer solo uno de los dos campos resuelto — el que
-- venga null no toca el valor que ya tenía esa fila.
create or replace function public.actualizar_repisas_notas_coleccion(p_token uuid, p_items jsonb)
returns int
language plpgsql security definer set search_path = public
as $$
declare
  v_count int := 0;
begin
  perform check_token(p_token);
  update coleccion c
    set repisa_id = coalesce((item->>'repisa_id')::uuid, c.repisa_id),
        nota = coalesce((item->>'nota')::numeric, c.nota)
  from jsonb_array_elements(p_items) as item
  where c.id = (item->>'id')::uuid;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- Borra un perfume de la colección de forma permanente (ej. lo devolvió
-- por venir roto/defectuoso). No lo mueve a ningún otro lado.
create or replace function public.eliminar_de_coleccion(p_token uuid, p_coleccion_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  delete from coleccion where id = p_coleccion_id;
end;
$$;

drop function if exists public.listar_lista_negra(uuid);
create or replace function public.listar_lista_negra(p_token uuid)
returns table (
  id uuid, nombre_perfume text, referencia text, motivo text, comentario text,
  tienda_probada_id uuid, tienda_nombre text, fecha date
)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select ln.id, ln.nombre_perfume, ln.referencia, ln.motivo, ln.comentario,
           ln.tienda_probada_id, t.nombre, ln.fecha
    from lista_negra ln
    left join tiendas t on t.id = ln.tienda_probada_id
    order by ln.nombre_perfume;
end;
$$;

-- Edita nombre/referencia/motivo/comentario (ej. para corregir errores de carga).
drop function if exists public.editar_lista_negra(uuid, uuid, text, text, text);
create or replace function public.editar_lista_negra(
  p_token uuid, p_lista_negra_id uuid, p_nombre_perfume text, p_referencia text, p_motivo text, p_comentario text
)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  if p_motivo is null or trim(p_motivo) = '' then
    raise exception 'El motivo es obligatorio';
  end if;
  update lista_negra
    set nombre_perfume = trim(p_nombre_perfume),
        referencia = nullif(trim(coalesce(p_referencia, '')), ''),
        motivo = trim(p_motivo),
        comentario = p_comentario
    where id = p_lista_negra_id;
end;
$$;

-- Borra un perfume de la lista negra de forma permanente (ej. duplicados
-- de la carga inicial).
create or replace function public.eliminar_de_lista_negra(p_token uuid, p_lista_negra_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  delete from lista_negra where id = p_lista_negra_id;
end;
$$;

-- ---------------------------------------------------------------------
-- 8. CHEQUEO DE DUPLICADOS
--    Devuelve todo lo necesario para que el frontend normalice y
--    compare nombres (minúsculas / sin tildes / sin espacios extra).
-- ---------------------------------------------------------------------

create or replace function public.listar_candidatos_duplicado(p_token uuid)
returns table (
  fuente text, nombre_perfume text, fecha date, motivo text, tienda_nombre text
)
language plpgsql security definer set search_path = public
as $$
begin
  perform check_token(p_token);
  return query
    select 'coleccion'::text, c.nombre_perfume, c.fecha_compra, null::text,
           coalesce(t.nombre, c.canal_compra)
    from coleccion c left join tiendas t on t.id = c.tienda_compra_id
    union all
    select 'lista_negra'::text, ln.nombre_perfume, ln.fecha, ln.motivo, t.nombre
    from lista_negra ln left join tiendas t on t.id = ln.tienda_probada_id
    union all
    select 'pendientes_compra'::text, pc.nombre_perfume, pc.fecha_prueba, null::text, t.nombre
    from pendientes_compra pc left join tiendas t on t.id = pc.tienda_probada_id
    union all
    select 'por_probar'::text, pp.nombre_perfume, pp.created_at::date, null::text, t.nombre
    from por_probar pp
    join por_probar_tienda ppt on ppt.por_probar_id = pp.id
    join tiendas t on t.id = ppt.tienda_id;
end;
$$;

-- ---------------------------------------------------------------------
-- 8b. EXPORTAR / BACKUP
-- ---------------------------------------------------------------------

create or replace function public.exportar_datos(p_token uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_result jsonb;
begin
  perform check_token(p_token);
  select jsonb_build_object(
    'generado_en', now(),
    'tiendas', (
      select coalesce(jsonb_agg(row_to_json(t) order by t.nombre), '[]'::jsonb)
      from tiendas t
    ),
    'por_probar', (
      select coalesce(jsonb_agg(row_to_json(x) order by x.nombre_perfume, x.tienda_nombre), '[]'::jsonb)
      from (
        select pp.id as por_probar_id, pp.nombre_perfume, pp.referencia, pp.destacado, pp.prioridad,
               ppt.id as por_probar_tienda_id, ppt.tienda_id, t.nombre as tienda_nombre,
               ppt.precio, ppt.comentario, ppt.disponibilidad, ppt.modalidad, ppt.es_tester
        from por_probar pp
        join por_probar_tienda ppt on ppt.por_probar_id = pp.id
        join tiendas t on t.id = ppt.tienda_id
      ) x
    ),
    'pendientes_compra', (
      select coalesce(jsonb_agg(row_to_json(x) order by x.fecha_prueba desc), '[]'::jsonb)
      from (
        select pc.id, pc.nombre_perfume, pc.referencia, pc.comentario, pc.fecha_prueba,
               t.nombre as tienda_nombre, pc.donde_comprar, tc.nombre as donde_comprar_tienda_nombre,
               pc.es_tester, pc.precio_registrado, pc.precios_tiendas
        from pendientes_compra pc
          left join tiendas t on t.id = pc.tienda_probada_id
          left join tiendas tc on tc.id = pc.donde_comprar_tienda_id
      ) x
    ),
    'pendientes_probar', (
      select coalesce(jsonb_agg(row_to_json(x) order by x.fecha desc), '[]'::jsonb)
      from (
        select pp.id, pp.nombre_perfume, pp.referencia, pp.comentario, pp.fecha, pp.motivo, pp.precio,
               t.nombre as tienda_nombre
        from pendientes_probar pp left join tiendas t on t.id = pp.tienda_agotado_id
      ) x
    ),
    'coleccion', (
      select coalesce(jsonb_agg(row_to_json(x) order by x.nombre_perfume), '[]'::jsonb)
      from (
        select c.id, c.nombre_perfume, c.referencia, c.comentario, c.canal_compra,
               c.precio, c.fecha_compra, c.nota, t.nombre as tienda_nombre, r.nombre as repisa_nombre
        from coleccion c
          left join tiendas t on t.id = c.tienda_compra_id
          left join repisas r on r.id = c.repisa_id
      ) x
    ),
    'lista_negra', (
      select coalesce(jsonb_agg(row_to_json(x) order by x.nombre_perfume), '[]'::jsonb)
      from (
        select ln.id, ln.nombre_perfume, ln.referencia, ln.motivo, ln.comentario, ln.fecha,
               t.nombre as tienda_nombre
        from lista_negra ln left join tiendas t on t.id = ln.tienda_probada_id
      ) x
    )
  ) into v_result;
  return v_result;
end;
$$;

-- Busca por nombre/referencia en todas las listas a la vez (una sola
-- RPC con UNION ALL, en vez de 7 llamadas en paralelo), para encontrar
-- rápido si un perfume ya está anotado en algún lado. "origen" identifica
-- la lista para que el cliente agrupe y sepa a qué pestaña ir.
create or replace function public.buscar_global(p_token uuid, p_query text)
returns table (
  origen text, id uuid, nombre_perfume text, referencia text,
  tienda_nombre text, fecha date, extra text
)
language plpgsql security definer set search_path = public
as $$
declare
  v_q text;
begin
  perform check_token(p_token);
  if trim(coalesce(p_query, '')) = '' then
    return;
  end if;
  v_q := '%' || trim(p_query) || '%';

  return query
    select 'coleccion'::text, c.id, c.nombre_perfume, c.referencia, t.nombre, c.fecha_compra, null::text
    from coleccion c left join tiendas t on t.id = c.tienda_compra_id
    where c.nombre_perfume ilike v_q or coalesce(c.referencia, '') ilike v_q
    union all
    select 'lista_negra'::text, ln.id, ln.nombre_perfume, ln.referencia, t.nombre, ln.fecha, ln.motivo
    from lista_negra ln left join tiendas t on t.id = ln.tienda_probada_id
    where ln.nombre_perfume ilike v_q or coalesce(ln.referencia, '') ilike v_q
    union all
    select 'por_probar'::text, pp.id, pp.nombre_perfume, pp.referencia, t.nombre, null::date, null::text
    from por_probar pp
    join por_probar_tienda ppt on ppt.por_probar_id = pp.id
    join tiendas t on t.id = ppt.tienda_id
    where pp.nombre_perfume ilike v_q or coalesce(pp.referencia, '') ilike v_q
    union all
    select 'pendientes_compra'::text, pc.id, pc.nombre_perfume, pc.referencia, t.nombre, pc.fecha_prueba, null::text
    from pendientes_compra pc left join tiendas t on t.id = pc.tienda_probada_id
    where pc.nombre_perfume ilike v_q or coalesce(pc.referencia, '') ilike v_q
    union all
    select (case when pp2.motivo = 'sin_probador' then 'sin_probador' else 'sin_stock' end)::text,
           pp2.id, pp2.nombre_perfume, pp2.referencia, t.nombre, pp2.fecha, null::text
    from pendientes_probar pp2 left join tiendas t on t.id = pp2.tienda_agotado_id
    where pp2.nombre_perfume ilike v_q or coalesce(pp2.referencia, '') ilike v_q
    union all
    select 'agotados'::text, a.id, a.nombre_perfume, a.referencia, null::text, a.fecha, null::text
    from agotados a
    where a.nombre_perfume ilike v_q or coalesce(a.referencia, '') ilike v_q
    order by 1, 3;
end;
$$;

-- Texto plano listo para pegar en otro chat: solo lo agregado a Colección
-- y Lista Negra en las últimas p_horas horas (por defecto 48), no un
-- dump completo como exportar_datos.
create or replace function public.generar_reporte_seguimiento(p_token uuid, p_horas int default 48)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_coleccion text;
  v_lista_negra text;
  v_desde timestamptz;
begin
  perform check_token(p_token);
  v_desde := now() - (p_horas::text || ' hours')::interval;

  select string_agg(
    format('%s. %s — %s — %s — %s — %s',
      x.rn, x.nombre_perfume, x.referencia, x.precio, x.tienda, x.fecha),
    E'\n' order by x.rn
  )
  into v_coleccion
  from (
    select row_number() over (order by c.created_at) as rn,
           c.nombre_perfume,
           coalesce(nullif(c.referencia, ''), 'sin referencia') as referencia,
           coalesce(c.precio::text, 'sin precio') as precio,
           coalesce(t.nombre, c.canal_compra, 'sin especificar') as tienda,
           to_char(c.fecha_compra, 'DD-MM-YYYY') as fecha
    from coleccion c
    left join tiendas t on t.id = c.tienda_compra_id
    where c.created_at > v_desde
  ) x;

  select string_agg(
    format('%s. %s — %s — %s — %s',
      x.rn, x.nombre_perfume, x.motivo, x.tienda, x.fecha),
    E'\n' order by x.rn
  )
  into v_lista_negra
  from (
    select row_number() over (order by ln.created_at) as rn,
           ln.nombre_perfume, ln.motivo,
           coalesce(t.nombre, 'sin especificar') as tienda,
           to_char(ln.fecha, 'DD-MM-YYYY') as fecha
    from lista_negra ln
    left join tiendas t on t.id = ln.tienda_probada_id
    where ln.created_at > v_desde
  ) x;

  if v_coleccion is null and v_lista_negra is null then
    return format('No hay novedades en las últimas %s horas.', p_horas);
  end if;

  return format('=== NUEVO EN COLECCIÓN (últimas %s h) ===', p_horas) || E'\n'
    || coalesce(v_coleccion, '(sin novedades)') || E'\n\n'
    || format('=== NUEVO EN LISTA NEGRA (últimas %s h) ===', p_horas) || E'\n'
    || coalesce(v_lista_negra, '(sin novedades)');
end;
$$;

-- ---------------------------------------------------------------------
-- 9. IMPORTACIÓN MASIVA
--    Cada función recibe un jsonb array de objetos ya armados por el
--    frontend (que resuelve nombres de tienda a id llamando listar_tiendas).
-- ---------------------------------------------------------------------

create or replace function public.importar_coleccion(p_token uuid, p_items jsonb)
returns int
language plpgsql security definer set search_path = public
as $$
declare
  v_count int := 0;
begin
  perform check_token(p_token);
  insert into coleccion (nombre_perfume, referencia, comentario, tienda_compra_id, canal_compra, precio, fecha_compra)
  select
    item->>'nombre_perfume',
    nullif(item->>'referencia', ''),
    nullif(item->>'comentario', ''),
    nullif(item->>'tienda_compra_id', '')::uuid,
    nullif(item->>'canal_compra', ''),
    nullif(item->>'precio', '')::numeric,
    coalesce(nullif(item->>'fecha_compra', '')::date, current_date)
  from jsonb_array_elements(p_items) as item;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.importar_lista_negra(p_token uuid, p_items jsonb)
returns int
language plpgsql security definer set search_path = public
as $$
declare
  v_count int := 0;
begin
  perform check_token(p_token);
  insert into lista_negra (nombre_perfume, referencia, motivo, tienda_probada_id, comentario, fecha)
  select
    item->>'nombre_perfume',
    nullif(item->>'referencia', ''),
    coalesce(nullif(item->>'motivo', ''), 'Sin especificar'),
    nullif(item->>'tienda_probada_id', '')::uuid,
    nullif(item->>'comentario', ''),
    coalesce(nullif(item->>'fecha', '')::date, current_date)
  from jsonb_array_elements(p_items) as item;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- p_items: [{ id, referencia }, ...] — actualiza SOLO el campo referencia
-- de filas ya existentes (a diferencia de importar_*, que crea filas
-- nuevas). Pensado para completar con ayuda de una IA las referencias
-- que quedaron vacías en perfumes cargados antes de tener ese campo.
create or replace function public.actualizar_referencias_coleccion(p_token uuid, p_items jsonb)
returns int
language plpgsql security definer set search_path = public
as $$
declare
  v_count int := 0;
begin
  perform check_token(p_token);
  update coleccion c
    set referencia = nullif(trim(item->>'referencia'), '')
  from jsonb_array_elements(p_items) as item
  where c.id = (item->>'id')::uuid;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.actualizar_referencias_lista_negra(p_token uuid, p_items jsonb)
returns int
language plpgsql security definer set search_path = public
as $$
declare
  v_count int := 0;
begin
  perform check_token(p_token);
  update lista_negra ln
    set referencia = nullif(trim(item->>'referencia'), '')
  from jsonb_array_elements(p_items) as item
  where ln.id = (item->>'id')::uuid;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- items: [{ nombre_perfume, referencia, tiendas: [{tienda_id, precio, comentario, disponibilidad, modalidad}, ...] }]
create or replace function public.importar_por_probar(p_token uuid, p_items jsonb)
returns int
language plpgsql security definer set search_path = public
as $$
declare
  v_perfume jsonb;
  v_tienda jsonb;
  v_id uuid;
  v_count int := 0;
begin
  perform check_token(p_token);
  for v_perfume in select * from jsonb_array_elements(p_items) loop
    insert into por_probar (nombre_perfume, referencia)
      values (v_perfume->>'nombre_perfume', nullif(v_perfume->>'referencia', ''))
      returning id into v_id;
    for v_tienda in select * from jsonb_array_elements(coalesce(v_perfume->'tiendas', '[]'::jsonb)) loop
      insert into por_probar_tienda (por_probar_id, tienda_id, precio, comentario, disponibilidad, modalidad)
        values (
          v_id,
          (v_tienda->>'tienda_id')::uuid,
          nullif(v_tienda->>'precio', '')::numeric,
          nullif(v_tienda->>'comentario', ''),
          coalesce(nullif(v_tienda->>'disponibilidad', ''), 'con_probador'),
          coalesce(nullif(v_tienda->>'modalidad', ''), 'comprar_aqui')
        );
    end loop;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- ---------------------------------------------------------------------
-- 10. PERMISOS: solo se puede EJECUTAR las funciones de arriba.
--     Nunca se otorga acceso directo a las tablas.
-- ---------------------------------------------------------------------

revoke all on function
  public.validar_pin, public.token_valido, public.check_token,
  public.listar_tiendas, public.crear_tienda, public.set_tienda_activa,
  public.listar_por_probar, public.crear_por_probar, public.agregar_tienda_a_por_probar,
  public.marcar_sin_probador, public.me_gusto, public.no_me_gusto,
  public.editar_por_probar, public.eliminar_por_probar_tienda, public.marcar_agotado,
  public.toggle_destacado, public.cambiar_tienda_por_probar, public.obtener_contadores,
  public.armar_snapshot_por_probar, public.registrar_tienda_descartada, public.restaurar_tienda_descartada,
  public.deshacer_movimiento, public.listar_movimientos_recientes,
  public.listar_pendientes_compra, public.ya_lo_compre,
  public.editar_pendiente_compra, public.eliminar_pendiente_compra,
  public.listar_pendientes_probar, public.volver_a_por_probar, public.eliminar_pendiente_probar,
  public.editar_pendiente_probar, public.listar_tiendas_descartadas,
  public.marcar_agotado_general, public.listar_agotados, public.editar_agotado,
  public.revisar_agotado, public.eliminar_agotado,
  public.listar_repisas, public.crear_repisa,
  public.listar_coleccion, public.editar_coleccion, public.eliminar_de_coleccion, public.listar_lista_negra,
  public.editar_lista_negra, public.eliminar_de_lista_negra,
  public.listar_candidatos_duplicado, public.exportar_datos, public.generar_reporte_seguimiento,
  public.buscar_global,
  public.importar_coleccion, public.importar_lista_negra, public.importar_por_probar,
  public.actualizar_referencias_coleccion, public.actualizar_referencias_lista_negra,
  public.actualizar_repisas_notas_coleccion
  from public;

-- Estas funciones NO validan token y solo las llaman otras funciones security
-- definer que sí lo validan (me_gusto / no_me_gusto / marcar_* / deshacer_movimiento):
-- armar_snapshot_por_probar (lee) y las dos de tiendas_descartadas (escriben). En Supabase "anon" suele recibir EXECUTE por defecto sobre las
-- funciones nuevas, así que se le quita explícitamente además de a "public".
revoke all on function public.armar_snapshot_por_probar(uuid) from public, anon, authenticated;
revoke all on function public.registrar_tienda_descartada(text, uuid, text) from public, anon, authenticated;
revoke all on function public.restaurar_tienda_descartada(text, uuid, jsonb) from public, anon, authenticated;

grant execute on function public.validar_pin(text) to anon;
grant execute on function public.token_valido(uuid) to anon;
grant execute on function public.listar_tiendas(uuid) to anon;
grant execute on function public.crear_tienda(uuid, text) to anon;
grant execute on function public.set_tienda_activa(uuid, uuid, boolean) to anon;
grant execute on function public.listar_por_probar(uuid) to anon;
grant execute on function public.crear_por_probar(uuid, text, text, uuid, numeric, text, text, text, numeric, boolean) to anon;
grant execute on function public.agregar_tienda_a_por_probar(uuid, uuid, uuid, numeric, text, text, text, boolean, boolean) to anon;
grant execute on function public.marcar_sin_probador(uuid, uuid) to anon;
grant execute on function public.me_gusto(uuid, uuid, numeric, text, uuid) to anon;
grant execute on function public.no_me_gusto(uuid, uuid, text) to anon;
grant execute on function public.editar_por_probar(uuid, uuid, text, text, numeric, text, text, text, numeric, boolean) to anon;
grant execute on function public.eliminar_por_probar_tienda(uuid, uuid) to anon;
grant execute on function public.marcar_agotado(uuid, uuid) to anon;
grant execute on function public.toggle_destacado(uuid, uuid, boolean) to anon;
grant execute on function public.cambiar_tienda_por_probar(uuid, uuid, uuid) to anon;
grant execute on function public.obtener_contadores(uuid) to anon;
grant execute on function public.deshacer_movimiento(uuid, uuid) to anon;
grant execute on function public.listar_movimientos_recientes(uuid) to anon;
grant execute on function public.exportar_datos(uuid) to anon;
grant execute on function public.listar_pendientes_compra(uuid) to anon;
grant execute on function public.editar_pendiente_compra(uuid, uuid, text, text, text, text, uuid, numeric, boolean) to anon;
grant execute on function public.eliminar_pendiente_compra(uuid, uuid) to anon;
grant execute on function public.ya_lo_compre(uuid, uuid, uuid, text, numeric) to anon;
grant execute on function public.listar_pendientes_probar(uuid) to anon;
grant execute on function public.volver_a_por_probar(uuid, uuid, uuid, numeric, text, text, text) to anon;
grant execute on function public.eliminar_pendiente_probar(uuid, uuid) to anon;
grant execute on function public.editar_pendiente_probar(uuid, uuid, text, text, text) to anon;
grant execute on function public.listar_tiendas_descartadas(uuid, text) to anon;
grant execute on function public.marcar_agotado_general(uuid, uuid) to anon;
grant execute on function public.listar_agotados(uuid) to anon;
grant execute on function public.editar_agotado(uuid, uuid, text, text, text) to anon;
grant execute on function public.revisar_agotado(uuid, uuid, uuid, numeric, text, text, text) to anon;
grant execute on function public.eliminar_agotado(uuid, uuid) to anon;
grant execute on function public.listar_repisas(uuid) to anon;
grant execute on function public.crear_repisa(uuid, text) to anon;
grant execute on function public.listar_coleccion(uuid) to anon;
grant execute on function public.editar_coleccion(uuid, uuid, text, text, text, uuid, numeric) to anon;
grant execute on function public.eliminar_de_coleccion(uuid, uuid) to anon;
grant execute on function public.listar_lista_negra(uuid) to anon;
grant execute on function public.editar_lista_negra(uuid, uuid, text, text, text, text) to anon;
grant execute on function public.eliminar_de_lista_negra(uuid, uuid) to anon;
grant execute on function public.listar_candidatos_duplicado(uuid) to anon;
grant execute on function public.buscar_global(uuid, text) to anon;
grant execute on function public.generar_reporte_seguimiento(uuid, int) to anon;
grant execute on function public.importar_coleccion(uuid, jsonb) to anon;
grant execute on function public.importar_lista_negra(uuid, jsonb) to anon;
grant execute on function public.importar_por_probar(uuid, jsonb) to anon;
grant execute on function public.actualizar_referencias_coleccion(uuid, jsonb) to anon;
grant execute on function public.actualizar_referencias_lista_negra(uuid, jsonb) to anon;
grant execute on function public.actualizar_repisas_notas_coleccion(uuid, jsonb) to anon;

-- check_token, armar_snapshot_por_probar, registrar_tienda_descartada y
-- restaurar_tienda_descartada se llaman solo internamente
-- desde otras funciones security definer; no necesitan ejecutarse desde
-- el cliente (armar_snapshot_por_probar ni siquiera valida token, así
-- que es importante que quede sin grant a anon).

-- =====================================================================
-- Fin del schema. Después de ejecutar este script, define tu PIN
-- siguiendo las instrucciones de SETUP.md, sección "Definir tu PIN".
-- =====================================================================
