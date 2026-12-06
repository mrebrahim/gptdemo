# NOVA Fashion

A responsive fashion storefront backed by Supabase. The app includes product browsing, search and filters, product details, bag, wishlist, account registration and login, order history, pay-on-delivery checkout, and an admin view for products and order status.

## Run locally

```bash
npm install
cp .env.example .env.local
npm run dev
```

On Windows PowerShell, use `Copy-Item .env.example .env.local` instead of `cp` if needed. The sample environment contains only the public Supabase URL and publishable key. Never put a service role key in a Vite environment variable.

## Database

The connected `gptdemo` Supabase project has the schema and 12 sample products from [`supabase/schema.sql`](supabase/schema.sql), plus contact and newsletter tables from [`supabase/communications.sql`](supabase/communications.sql). The scripts enable RLS on every storefront table. Product prices and stock are checked inside a transaction when an authenticated user places an order. A separate migration restricts an existing project event-trigger function's client permissions.

To use another Supabase project, apply the schema there and set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` in `.env.local`. Configure Supabase Auth email confirmation and Site URL for the deployed domain.

## Admin access

The admin screen is available at `/admin` to users whose **Auth app metadata** has `role: "admin"`. Set this only through a trusted server or the Supabase dashboard. Never use user metadata to grant access. The database policies also check app metadata.

## Checkout and launch limits

The current checkout places pay-on-delivery orders. It does not collect card details or charge customers. Before launching, connect a payment provider and configure its server-side webhook, tax rules, shipping zones, transactional email, and real product imagery. The sample policies and informational copy should be reviewed for the jurisdictions where the store operates. The current wishlist and bag are saved in the browser; they do not sync across devices. Contact messages and newsletter addresses are stored in Supabase, but no automatic email is sent until a communications service is connected.

For a static host, configure an SPA fallback so routes such as `/shop` return `index.html`.
