-- Run once, after creating your own account on www.lindsutils.com (Admin › Sign in › Create account).
-- Change the email if you signed up with a different one.
insert into public.team (user_id, email)
select id, lower(email) from auth.users where lower(email) = lower('awelenkem@businessarchitectz.com')
on conflict do nothing
returning email as admin_added;
