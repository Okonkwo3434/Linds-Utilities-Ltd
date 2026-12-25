# Linds Utilities Ltd

Website for Linds Utilities (v3.8). A single self-contained page, deployed on Vercel as a static site.

## Vendor stores and websites

Every vendor on LindsMarket has a store with everything they sell. Each vendor also gets a website at `/shop/<name>` with their own logo, banner, colour, story and WhatsApp button. Vendors create an account on the Vendors/OEMs page, open a store and add products. A product goes live when the Linds team approves it in Admin › Store products. Price and stock changes go straight through; any other change is reviewed again.

A vendor's contact number is only visible to the Linds team. Their WhatsApp number shows only if they fill it in.

## Database

Linds has its own Supabase project, separate from every other business. The address and public key are in `LINDS_DB` in `index.html`. Never add a secret or service_role key.

- `supabase/schema.sql`: tables and access rules. Safe to run again.
- `supabase/first-admin.sql`: makes the first account a team member. Run once, after that person has created their account.

It holds enquiries, orders, institution registrations, vendors, products, photos, published settings and Admin records. Customer sign-in, wallets and bill payments on the Account and Pay pages are still kept in the visitor's own browser.
