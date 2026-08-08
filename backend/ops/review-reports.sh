#!/usr/bin/env bash
#
# Moderation triage.
#
# There is no admin console and no review queue. A report lands in ContentReport, and the
# only automated consequence is that a message hides itself once three *distinct* people
# have reported it. Nothing notifies anyone. This script is the review process: run it,
# read it, act with the statements printed at the end.
#
#   ssh -i <key> ubuntu@<host> 'sudo bash -s' < backend/ops/review-reports.sh
#
# Profile reports are recorded but never acted on automatically — auto-hiding a profile on
# three reports would be trivially weaponisable, so those need a person every time.
PSQL="docker exec swisssig-postgres-1 psql -U swisssig -d swisssig"

echo "=== open reports, most-reported first ==="
$PSQL -c "
select r.\"targetType\", r.\"targetId\",
       count(*) as reports,
       string_agg(distinct r.reason::text, ', ') as reasons,
       max(r.\"createdAt\") as latest,
       case when p.\"hiddenAt\" is not null then 'HIDDEN' else 'visible' end as state
from \"ContentReport\" r
left join \"HackathonPost\" p on p.id = r.\"targetId\" and r.\"targetType\" = 'POST'
group by r.\"targetType\", r.\"targetId\", p.\"hiddenAt\"
order by count(*) desc, max(r.\"createdAt\") desc
limit 30;"

echo "=== what a reported message actually says ==="
$PSQL -c "
select p.id, u.email as author, left(p.body, 90) as body,
       p.\"hiddenAt\", count(r.id) as reports
from \"HackathonPost\" p
join \"User\" u on u.id = p.\"userId\"
join \"ContentReport\" r on r.\"targetId\" = p.id and r.\"targetType\" = 'POST'
group by p.id, u.email, p.\"hiddenAt\"
order by count(r.id) desc
limit 20;"

echo "=== reported profiles (nothing is automated for these) ==="
$PSQL -c "
select r.\"targetId\", u.email, pr.college, left(coalesce(pr.bio,''), 60) as bio,
       count(*) as reports, string_agg(distinct r.reason::text, ', ') as reasons
from \"ContentReport\" r
join \"UserProfile\" pr on pr.\"userId\" = r.\"targetId\"
join \"User\" u on u.id = r.\"targetId\"
where r.\"targetType\" = 'PROFILE'
group by r.\"targetId\", u.email, pr.college, pr.bio
order by count(*) desc
limit 20;"

echo
echo "To restore a message wrongly hidden:"
echo "  $PSQL -c \"update \\\"HackathonPost\\\" set \\\"hiddenAt\\\" = null where id = '<post-id>'\""
echo "To hide one manually:"
echo "  $PSQL -c \"update \\\"HackathonPost\\\" set \\\"hiddenAt\\\" = now() where id = '<post-id>'\""
echo "To remove everything an account posted:"
echo "  $PSQL -c \"update \\\"HackathonPost\\\" set \\\"hiddenAt\\\" = now() where \\\"userId\\\" = '<user-id>'\""
