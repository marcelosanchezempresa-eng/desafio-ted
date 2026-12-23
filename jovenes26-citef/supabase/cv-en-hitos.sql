-- Muestra en la libreta (pestaña Hitos) los CV guardados desde el armador.
-- Ejecutar una sola vez en Supabase → SQL Editor. No borra ni cambia ningún dato.
-- Solo lo pueden leer la coordinación y quien tenga asignado Lecto Escritura. La cédula y la foto no se envían.
create or replace function public.cv_entregas() returns jsonb
language plpgsql stable security definer set search_path = public, pg_catalog as $$
begin
  if not coalesce(public.puede_comp('lectoescritura'), false) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  return (
    with av as (
      select a.nombre, a.creado,
             case jsonb_typeof(to_jsonb(a) -> 'avance') when 'string' then (to_jsonb(a) ->> 'avance')::jsonb
                  when 'object' then to_jsonb(a) -> 'avance' else '{}'::jsonb end as cv,
             coalesce(nullif(trim(a.documento::text), ''), nullif(lower(trim(a.nombre)), ''), 'sin-dato') as k
      from public.cv_avances a),
    txt as (select av.*, (select jsonb_object_agg(c.key, c.value) from jsonb_each(av.cv) c
              where c.key in ('nombre','titular','tel','email','ciudad','perfil','exp','formacion','cursos','otras','habT','habB','idiomas')) as t from av),
    ult as (select distinct on (k) k, nombre, creado, cv, t, count(*) over (partition by k) as n from txt order by k, creado desc nulls last)
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', md5(u.k), 'nombre', coalesce(nullif(trim(u.cv ->> 'nombre'), ''), u.nombre), 'creado', u.creado, 'versiones', u.n,
      'cv', u.cv - 'documento' - 'foto',
      -- true: el texto es igual al de la última versión anterior a las observaciones
      'igual', coalesce((select a.t = u.t from txt a where a.k = u.k and a.creado < u.creado and a.creado <
                 (select max(c.created_at) from public.cv_comentarios c where c.clave = u.k and c.autor = 'Marcelo' and c.created_at <= u.creado)
                 order by a.creado desc limit 1), false),
      'obs', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'seccion', c.seccion, 'texto', c.texto, 'created_at', c.created_at) order by c.created_at), '[]'::jsonb)
              from public.cv_comentarios c where c.clave = u.k and c.autor = 'Marcelo'))
      order by u.creado desc), '[]'::jsonb)
    from ult u);
end $$;
revoke all on function public.cv_entregas() from public, anon;
grant execute on function public.cv_entregas() to authenticated;
notify pgrst, 'reload schema';
select 'Listo: los CV ya se pueden ver en la pestaña Hitos' as resultado;
