-- =============================================================================
-- 013: "Arrecadado" e "Financeiro do evento" só com dinheiro de pedidos pagos
-- O arrecadado já somava só pedidos com status 'paid'. Mas a receita bruta e os
-- descontos incluíam as cortesias (pedido 'paid' de R$ 0 com o preço cheio
-- lançado como desconto), e a receita bruta ficava maior do que o que entrou.
-- Agora receita bruta, descontos, taxa e arrecadado contam só pedidos pagos de
-- verdade (Pix ou cartão). Pendente, expirado, cancelado, estornado e aguardando
-- estorno ficam de fora. Cortesias continuam contadas em seats_courtesy.
-- Mesmas colunas, na mesma ordem: o app não muda de contrato.
-- =============================================================================

create or replace view event_summary with (security_invoker = true) as
select e.id as event_id, e.org_id, e.name, e.capacity,
       e.seats_sold, e.seats_reserved,
       e.capacity - e.seats_sold - e.seats_reserved as seats_available,
       coalesce(sum(o.seats) filter (where o.status = 'paid' and o.payment_method = 'courtesy'), 0) as seats_courtesy,
       coalesce(sum(o.subtotal_cents) filter (where o.status = 'paid' and o.payment_method <> 'courtesy'), 0) as gross_cents,
       coalesce(sum(o.discount_cents) filter (where o.status = 'paid' and o.payment_method <> 'courtesy'), 0) as discount_cents,
       coalesce(sum(o.fee_cents)      filter (where o.status = 'paid' and o.payment_method <> 'courtesy'), 0) as fee_cents,
       coalesce(sum(o.total_cents)    filter (where o.status = 'paid' and o.payment_method <> 'courtesy'), 0) as collected_cents
  from events e
  left join orders o on o.event_id = e.id
 group by e.id;

-- Resultado da festa: mesma regra no arrecadado dos ingressos
create or replace function api_festa_result(p_secret text, p_slug text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e events%rowtype;
begin
  perform private.assert_secret(p_secret);
  select * into e from events where slug = p_slug;
  if not found then return null; end if;
  return jsonb_build_object(
    'event', jsonb_build_object('id', e.id, 'name', e.name, 'slug', e.slug, 'starts_at', e.starts_at,
                                'venue_name', e.venue_name, 'capacity', e.capacity, 'timezone', e.timezone),
    'tickets', (select jsonb_build_object(
        'collected_cents', coalesce(sum(o.total_cents) filter (where o.payment_method <> 'courtesy'), 0),
        'orders', count(*),
        'seats', coalesce(sum(o.seats), 0),
        'courtesy_seats', coalesce(sum(o.seats) filter (where o.payment_method = 'courtesy'), 0))
      from orders o where o.event_id = e.id and o.status = 'paid'),
    'checkins', (select count(*) from checkins c where c.event_id = e.id and c.result = 'accepted'),
    'bar', (select jsonb_build_object(
        'revenue_cents', coalesce(sum(i.qty * i.unit_price_cents), 0),
        'cost_cents', coalesce(sum(i.qty * i.unit_cost_cents), 0),
        'units', coalesce(sum(i.qty), 0),
        'sales', count(distinct s.id))
      from bar_sales s join bar_sale_items i on i.sale_id = s.id
      where s.event_id = e.id and not s.canceled)
  );
end $$;

-- create or replace mantém as permissões já dadas em 005.
