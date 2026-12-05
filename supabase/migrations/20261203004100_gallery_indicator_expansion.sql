-- Additional editable starter skills, preserving existing settings and inactive rows.
insert into public.ecd_indicators(institution_id,class_id,area,indicator)
select c.institution_id,c.id,v.area,case when lower(c.name) like 'kg%' then v.kg else v.early end
from public.school_classes c cross join (values
('Communication & language','Imitates familiar sounds','Retells a short story'),('Communication & language','Points to familiar objects','Names familiar objects'),
('Physical development','Transfers objects between hands','Balances while moving'),('Physical development','Stacks large blocks','Draws controlled lines'),
('Personal, social & emotional','Expresses needs to caregiver','Expresses feelings in words'),('Personal, social & emotional','Participates in simple social play','Cooperates in group play'),
('Cognitive development','Explores cause and effect','Completes simple puzzles'),('Cognitive development','Matches familiar objects','Identifies colours and shapes'),
('Early numeracy & thinking','Notices differences in quantity','Recognizes simple patterns'),('Early numeracy & thinking','Matches similar objects','Compares groups of objects'),
('Creativity & expression','Responds to music','Sings simple songs'),('Creativity & expression','Makes marks with safe materials','Uses colours to express ideas'),
('Self-care & independence','Participates in handwashing','Washes hands with guidance'),('Self-care & independence','Attempts to feed self','Organizes personal belongings')) v(area,early,kg)
where c.category='preschool' on conflict do nothing;
