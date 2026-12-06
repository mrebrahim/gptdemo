-- NOVA Fashion storefront schema. Apply to the connected Supabase project.
create extension if not exists pgcrypto;
create schema if not exists private;

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  description text not null default '',
  audience text not null check (audience in ('Men','Women')),
  category text not null,
  collection text not null default 'Essentials',
  price numeric(10,2) not null check (price >= 0),
  compare_at_price numeric(10,2) check (compare_at_price is null or compare_at_price > price),
  image_url text not null,
  colors text[] not null default '{}',
  sizes text[] not null default '{}',
  badge text,
  stock integer not null default 0 check (stock >= 0),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id),
  shipping_address jsonb not null,
  subtotal numeric(10,2) not null check (subtotal >= 0),
  shipping numeric(10,2) not null check (shipping >= 0),
  total numeric(10,2) not null check (total >= 0),
  status text not null default 'pending' check (status in ('pending','processing','shipped','delivered','cancelled')),
  created_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  size text not null,
  quantity integer not null check (quantity > 0),
  unit_price numeric(10,2) not null check (unit_price >= 0)
);

create index if not exists products_audience_category_idx on public.products(audience,category);
create index if not exists orders_user_created_idx on public.orders(user_id,created_at desc);
create index if not exists order_items_order_idx on public.order_items(order_id);

alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;

create policy "Anyone can view active products" on public.products for select to anon, authenticated using (active or (select auth.jwt()->'app_metadata'->>'role') = 'admin');
create policy "Admins can insert products" on public.products for insert to authenticated with check ((select auth.jwt()->'app_metadata'->>'role') = 'admin');
create policy "Admins can update products" on public.products for update to authenticated using ((select auth.jwt()->'app_metadata'->>'role') = 'admin') with check ((select auth.jwt()->'app_metadata'->>'role') = 'admin');
create policy "Admins can delete products" on public.products for delete to authenticated using ((select auth.jwt()->'app_metadata'->>'role') = 'admin');
create policy "Customers view their own orders" on public.orders for select to authenticated using ((select auth.uid()) = user_id or (select auth.jwt()->'app_metadata'->>'role') = 'admin');
create policy "Admins update order status" on public.orders for update to authenticated using ((select auth.jwt()->'app_metadata'->>'role') = 'admin') with check ((select auth.jwt()->'app_metadata'->>'role') = 'admin');
create policy "Customers view their order items" on public.order_items for select to authenticated using (exists (select 1 from public.orders o where o.id = order_id and (o.user_id = (select auth.uid()) or (select auth.jwt()->'app_metadata'->>'role') = 'admin')));

grant usage on schema public to anon, authenticated;
grant select on public.products to anon, authenticated;
grant insert, update, delete on public.products to authenticated;
grant select on public.orders, public.order_items to authenticated;
grant update(status) on public.orders to authenticated;

-- The exposed RPC is invoker-only. The private function handles pricing and inventory
-- in one transaction, and its schema is not exposed through the Data API.
create or replace function private.place_order_impl(p_items jsonb, p_shipping_address jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_user uuid := auth.uid();
  v_order uuid;
  v_item jsonb;
  v_product public.products%rowtype;
  v_quantity integer;
  v_size text;
  v_subtotal numeric(10,2) := 0;
  v_shipping numeric(10,2);
begin
  if v_user is null then raise exception 'Sign in to place an order'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 30 then raise exception 'Your bag is empty or too large'; end if;
  if jsonb_typeof(p_shipping_address) <> 'object' or length(trim(coalesce(p_shipping_address->>'name',''))) < 2 or length(trim(coalesce(p_shipping_address->>'line1',''))) < 3 or length(trim(coalesce(p_shipping_address->>'city',''))) < 2 or length(trim(coalesce(p_shipping_address->>'country',''))) < 2 or length(trim(coalesce(p_shipping_address->>'email',''))) < 5 then raise exception 'Complete your shipping details'; end if;
  -- Lock in deterministic order to avoid deadlocks across multi-item orders.
  perform 1 from public.products where id in (select (item->>'product_id')::uuid from jsonb_array_elements(p_items) item) order by id for update;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_quantity := (v_item->>'quantity')::integer;
    v_size := v_item->>'size';
    if v_quantity < 1 or v_quantity > 20 then raise exception 'Invalid quantity'; end if;
    select * into v_product from public.products where id = (v_item->>'product_id')::uuid and active;
    if not found then raise exception 'A product is no longer available'; end if;
    if not v_size = any(v_product.sizes) then raise exception 'A selected size is unavailable'; end if;
    if v_product.stock < v_quantity then raise exception '% is out of stock', v_product.name; end if;
    v_subtotal := v_subtotal + v_product.price * v_quantity;
    update public.products set stock = stock - v_quantity where id = v_product.id;
  end loop;
  v_shipping := case when v_subtotal >= 100 then 0 else 9 end;
  insert into public.orders(user_id, shipping_address, subtotal, shipping, total)
  values(v_user,p_shipping_address,v_subtotal,v_shipping,v_subtotal+v_shipping) returning id into v_order;
  for v_item in select value from jsonb_array_elements(p_items) loop
    select * into v_product from public.products where id = (v_item->>'product_id')::uuid;
    insert into public.order_items(order_id,product_id,product_name,size,quantity,unit_price)
    values(v_order,v_product.id,v_product.name,v_item->>'size',(v_item->>'quantity')::integer,v_product.price);
  end loop;
  return v_order;
end $$;
revoke all on function private.place_order_impl(jsonb,jsonb) from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.place_order_impl(jsonb,jsonb) to authenticated;

create or replace function public.place_order(p_items jsonb, p_shipping_address jsonb)
returns uuid language sql security invoker set search_path = public, pg_temp as $$
  select private.place_order_impl(p_items,p_shipping_address);
$$;
revoke all on function public.place_order(jsonb,jsonb) from public, anon;
grant execute on function public.place_order(jsonb,jsonb) to authenticated;

insert into public.products (slug,name,description,audience,category,collection,price,compare_at_price,image_url,colors,sizes,badge,stock) values
('relaxed-cotton-shirt','Relaxed Cotton Shirt','An easy everyday shirt in breathable cotton, cut with a relaxed silhouette.','Men','Shirts','New Arrivals',68,null,'https://images.unsplash.com/photo-1598032895397-b9472444bf93?auto=format&fit=crop&w=1000&q=85',array['Stone','White'],array['S','M','L','XL'],'New',24),
('everyday-ribbed-tank','Everyday Ribbed Tank','A soft foundational layer with a close, comfortable fit.','Women','Tops','Essentials',38,null,'https://images.unsplash.com/photo-1503342217505-b0a15ec3261c?auto=format&fit=crop&w=1000&q=85',array['Black','Cream'],array['XS','S','M','L'],'Best seller',30),
('wide-leg-trouser','Wide Leg Trouser','Fluid tailoring for days that move.','Women','Trousers','Sale',89,112,'https://images.unsplash.com/photo-1591047139829-d91aecb6caea?auto=format&fit=crop&w=1000&q=85',array['Sand','Black'],array['XS','S','M','L'],'Sale',20),
('structured-denim-jacket','Structured Denim Jacket','A lasting layer in sturdy denim.','Men','Jackets','New Arrivals',118,null,'https://images.unsplash.com/photo-1544923246-77307dd654cb?auto=format&fit=crop&w=1000&q=85',array['Indigo'],array['S','M','L','XL'],'New',18),
('weekend-hoodie','Weekend Hoodie','Soft, weighty comfort for slower days.','Men','Hoodies','Essentials',78,null,'https://images.unsplash.com/photo-1556821840-3a63f95609a7?auto=format&fit=crop&w=1000&q=85',array['Grey','Black'],array['S','M','L','XL'],null,22),
('modern-midi-dress','Modern Midi Dress','An effortless silhouette made for plans and possibilities.','Women','Dresses','Best Sellers',109,null,'https://images.unsplash.com/photo-1539008835657-9e8e9680c956?auto=format&fit=crop&w=1000&q=85',array['Black','Cream'],array['XS','S','M','L'],'Best seller',19),
('classic-crew-tee','Classic Crew Tee','The clean-lined tee that goes with everything.','Men','T-Shirts','Essentials',35,null,'https://images.unsplash.com/photo-1521572163474-6864f9cf17ab?auto=format&fit=crop&w=1000&q=85',array['White','Black','Grey'],array['S','M','L','XL'],null,45),
('soft-knit-cardigan','Soft Knit Cardigan','A quiet layer with a soft hand feel.','Women','Tops','Winter Collection',94,null,'https://images.unsplash.com/photo-1434389677669-e08b4cac3105?auto=format&fit=crop&w=1000&q=85',array['Cream','Brown'],array['XS','S','M','L'],'New',17),
('straight-leg-denim','Straight Leg Denim','Everyday denim with a timeless straight cut.','Women','Jeans','Best Sellers',96,null,'https://images.unsplash.com/photo-1541099649105-f69ad21f3246?auto=format&fit=crop&w=1000&q=85',array['Indigo','Black'],array['XS','S','M','L'],null,26),
('lightweight-overshirt','Lightweight Overshirt','A versatile top layer for in-between days.','Men','Shirts','Summer Collection',84,105,'https://images.unsplash.com/photo-1620012253295-c15cc3e65df4?auto=format&fit=crop&w=1000&q=85',array['Olive','Stone'],array['S','M','L','XL'],'Sale',13),
('easy-linen-blouse','Easy Linen Blouse','Light, breathable linen with a relaxed drape.','Women','Blouses','Summer Collection',72,null,'https://images.unsplash.com/photo-1539109136881-3be0616acf4b?auto=format&fit=crop&w=1000&q=85',array['White','Sand'],array['XS','S','M','L'],null,21),
('everyday-jogger','Everyday Jogger','An easy fit for movement and downtime.','Men','Sportswear','Essentials',64,null,'https://images.unsplash.com/photo-1517438476312-10d79c077509?auto=format&fit=crop&w=1000&q=85',array['Black','Grey'],array['S','M','L','XL'],null,28)
on conflict (slug) do nothing;
