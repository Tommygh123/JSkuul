-- Editable starter indicators only for areas without any existing configuration.
insert into public.ecd_indicators(institution_id,class_id,area,indicator)
select c.institution_id,c.id,v.area,case when lower(c.name) like 'kg%' then v.kg else v.early end
from public.school_classes c cross join (values
('Communication & language','Responds to familiar sounds or words','Answers simple questions in sentences'),
('Physical development','Reaches for and manipulates objects','Uses pencils and scissors with control'),
('Personal, social & emotional','Responds to familiar caregivers','Takes turns and shares materials'),
('Cognitive development','Explores familiar objects','Sorts objects by colour or shape'),
('Early numeracy & thinking','Explores groups of objects','Counts a small group of objects'),
('Creativity & expression','Explores sounds and colours','Creates drawings using shapes and colours'),
('Self-care & independence','Participates in familiar care routines','Completes simple self-care routines')) v(area,early,kg)
where c.category='preschool' and not exists(select 1 from public.ecd_indicators x where x.institution_id=c.institution_id and x.class_id=c.id and x.area=v.area)
on conflict do nothing;
