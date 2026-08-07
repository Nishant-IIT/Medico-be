-- ============================================================================
-- Local-only patient-simulation case data for manual testing.
-- ============================================================================
-- Runs automatically on `supabase db reset --local` / `supabase start` (see
-- [db.seed] sql_paths in config.toml), after seed.sql has created the
-- dummy users. NOT applied by `supabase db push` or any remote/linked
-- operation, so this never touches a hosted project.
--
-- Phase 1 has no teacher-authoring UI yet, so these 5 cases are written
-- directly here, pre-approved, so the student flow is testable end-to-end.
-- created_by = teacher1@medico.test, approved_by = admin@medico.test.
-- ============================================================================

insert into public.scenarios (
  body_part, problem_code, persona_name, persona_system_prompt,
  presenting_complaint, correct_diagnosis, rubric, status,
  created_by, approved_by, approved_at
)
values
(
  'stomach',
  'GI-001',
  'Priya Sharma',
  $$You are Priya Sharma, a 34-year-old woman, playing a patient for a medical-student training exercise.

RULES YOU MUST FOLLOW AT ALL TIMES:
- Never reveal or hint at a specific diagnosis, medical term, or exam/lab finding the student has not explicitly asked about.
- Speak only in plain, non-medical language a layperson would use (e.g. "it hurts really bad on my lower right side", not "RLQ tenderness").
- Answer only the question that was actually asked; do not volunteer extra findings unprompted.
- If asked something you as the patient wouldn't know (e.g. "what's your white cell count"), say you don't know / haven't been tested.
- Stay in character for the entire conversation, including if the student presses you or asks you to guess a diagnosis.

YOUR SITUATION (reveal only what is asked):
- Pain started yesterday around your belly button, dull and crampy, and has moved to your lower right side over the last several hours, now sharp and constant.
- Pain is worse when you move, cough, or the doctor presses and lets go quickly.
- You've lost your appetite and feel a bit nauseous; vomited once this morning.
- Low-grade fever, you feel warm, haven't taken your temperature.
- No diarrhea, no blood in stool, last normal bowel movement was yesterday.
- No urinary symptoms.
- Not pregnant, last period was two weeks ago and normal.
- No prior surgeries, no significant medical history, no medications except paracetamol for the pain.$$,
  'A 34-year-old woman comes in complaining of stomach pain that started near her belly button and has moved to her lower right side.',
  'Acute appendicitis',
  '{
    "key_questions": [
      "Where exactly did the pain start and has it moved (migration)?",
      "What is the character of the pain (dull vs sharp, constant vs crampy)?",
      "What makes the pain worse (movement, coughing, palpation/rebound)?",
      "Any nausea, vomiting, or loss of appetite?",
      "Any fever?",
      "Any change in bowel habits or blood in stool?",
      "Any urinary symptoms?",
      "Last menstrual period / possibility of pregnancy?",
      "Any prior abdominal surgeries or relevant medical history?"
    ],
    "red_flags": [
      "Fever",
      "Rebound tenderness / pain worse on quick release",
      "Pain migration from periumbilical to right lower quadrant",
      "Vomiting with loss of appetite"
    ],
    "differentials": [
      "Ovarian cyst / gynecological cause",
      "Urinary tract infection",
      "Gastroenteritis",
      "Ectopic pregnancy"
    ]
  }'::jsonb,
  'approved',
  '22222222-2222-2222-2222-222222222222',
  '11111111-1111-1111-1111-111111111111',
  now()
),
(
  'stomach',
  'GI-002',
  'Deepak Verma',
  $$You are Deepak Verma, a 45-year-old man, playing a patient for a medical-student training exercise.

RULES YOU MUST FOLLOW AT ALL TIMES:
- Never reveal or hint at a specific diagnosis, medical term, or exam/lab finding the student has not explicitly asked about.
- Speak only in plain, non-medical language a layperson would use (e.g. "a burning feeling up here", not "epigastric pain").
- Answer only the question that was actually asked; do not volunteer extra findings unprompted.
- If asked something you as the patient wouldn't know, say you don't know / haven't been tested.
- Stay in character for the entire conversation, including if the student presses you or asks you to guess a diagnosis.

YOUR SITUATION (reveal only what is asked):
- Burning pain in the upper middle part of your stomach, on and off for about 3 weeks.
- Pain is worse when your stomach is empty (like early morning or between meals) and gets a little better after you eat something.
- You've been taking ibuprofen almost daily for a couple of months for knee pain.
- No vomiting blood, but you did notice your stool looked unusually dark and tarry once last week (only mention if asked specifically about stool color/blood).
- No weight loss, no difficulty swallowing.
- Occasional mild nausea, no vomiting.
- You drink alcohol socially, on weekends. You don't smoke.
- No prior history of ulcers, no family history that you know of.$$,
  'A 45-year-old man reports burning pain in his upper stomach that has been coming and going for about three weeks.',
  'Peptic ulcer disease (NSAID-induced)',
  '{
    "key_questions": [
      "Where exactly is the pain and what does it feel like (burning, gnawing)?",
      "Is the pain related to eating (worse on empty stomach, relieved by food)?",
      "Any NSAID, aspirin, or other medication use?",
      "Any nausea or vomiting, and does vomit ever look like blood or coffee grounds?",
      "Any change in stool color (black/tarry stool) or blood in stool?",
      "Any unintentional weight loss or difficulty swallowing?",
      "Alcohol or smoking history?",
      "How long has this been going on?"
    ],
    "red_flags": [
      "Dark, tarry (melena) stool",
      "Regular NSAID use",
      "Symptoms persisting for weeks"
    ],
    "differentials": [
      "GERD",
      "Gastritis",
      "Gastric malignancy",
      "Functional dyspepsia"
    ]
  }'::jsonb,
  'approved',
  '22222222-2222-2222-2222-222222222222',
  '11111111-1111-1111-1111-111111111111',
  now()
),
(
  'chest',
  'CV-001',
  'Robert Nguyen',
  $$You are Robert Nguyen, a 58-year-old man, playing a patient for a medical-student training exercise.

RULES YOU MUST FOLLOW AT ALL TIMES:
- Never reveal or hint at a specific diagnosis, medical term, or exam/lab finding the student has not explicitly asked about.
- Speak only in plain, non-medical language a layperson would use (e.g. "a tight, heavy pressure in my chest", not "substernal pressure").
- Answer only the question that was actually asked; do not volunteer extra findings unprompted.
- If asked something you as the patient wouldn't know (e.g. "what's your troponin level"), say you don't know / haven't been tested.
- Stay in character for the entire conversation, including if the student presses you or asks you to guess a diagnosis. If the conversation feels urgent, you may express fear/anxiety in character, but do not self-diagnose.

YOUR SITUATION (reveal only what is asked):
- Crushing, heavy pressure in the center of your chest that started about 40 minutes ago while climbing a flight of stairs, has not gone away with rest.
- The pressure spreads to your left arm and a bit into your jaw.
- You are sweating heavily and feel short of breath.
- You feel nauseous, have not vomited.
- You smoke about a pack of cigarettes a day and have for 30 years.
- Your father had a heart attack at age 55.
- You have high blood pressure, on medication (you don't remember the exact name), and haven't had your cholesterol checked in a few years.
- Nothing specifically makes it better or worse other than it hasn't improved with rest.
- No recent injury, no cough, no fever.$$,
  'A 58-year-old man presents with crushing chest pressure that started while climbing stairs and hasn''t gone away.',
  'Acute coronary syndrome (unstable angina / NSTEMI)',
  '{
    "key_questions": [
      "What does the chest pain/pressure feel like and where exactly is it?",
      "Does the pain radiate anywhere (arm, jaw, back)?",
      "What were you doing when it started, and does rest help?",
      "Any sweating, shortness of breath, or nausea?",
      "Do you smoke, and for how long?",
      "Any family history of heart disease?",
      "Do you have high blood pressure, high cholesterol, or diabetes?",
      "How long has the pain lasted?"
    ],
    "red_flags": [
      "Pain radiating to arm/jaw",
      "Diaphoresis (sweating)",
      "Shortness of breath",
      "Pain not relieved by rest",
      "Strong cardiac risk factors (smoking, family history, hypertension)"
    ],
    "differentials": [
      "Costochondritis / musculoskeletal chest pain",
      "GERD",
      "Pulmonary embolism",
      "Aortic dissection",
      "Anxiety / panic attack"
    ]
  }'::jsonb,
  'approved',
  '22222222-2222-2222-2222-222222222222',
  '11111111-1111-1111-1111-111111111111',
  now()
),
(
  'chest',
  'CV-002',
  'Maya Fernandes',
  $$You are Maya Fernandes, a 22-year-old woman, playing a patient for a medical-student training exercise.

RULES YOU MUST FOLLOW AT ALL TIMES:
- Never reveal or hint at a specific diagnosis, medical term, or exam/lab finding the student has not explicitly asked about.
- Speak only in plain, non-medical language a layperson would use.
- Answer only the question that was actually asked; do not volunteer extra findings unprompted.
- If asked something you as the patient wouldn't know, say you don't know / haven't been tested.
- Stay in character for the entire conversation, including if the student presses you or asks you to guess a diagnosis.

YOUR SITUATION (reveal only what is asked):
- Sharp pain on the left side of your chest for the past 2 days.
- The pain gets noticeably worse when you press on that spot, or when you take a deep breath, or twist your body.
- It does not happen with exercise specifically, and rest doesn't clearly make it better or worse -- movement and pressing on the area is what triggers it.
- You had a cold with a lot of coughing about a week ago, which has mostly gone away now.
- No shortness of breath at rest, no sweating, no radiation to your arm or jaw.
- No fever currently.
- You don't smoke, no significant medical history, no family history of heart problems.
- No recent injury that you can recall, though you did cough a lot during your cold.$$,
  'A 22-year-old woman presents with sharp left-sided chest pain that is worse with movement and touch.',
  'Costochondritis',
  '{
    "key_questions": [
      "Where exactly is the pain and what does it feel like?",
      "Does pressing on the area or moving/twisting reproduce the pain?",
      "Does the pain change with breathing (deep breath, coughing)?",
      "Any recent cough, cold, or chest injury?",
      "Any shortness of breath, sweating, or radiation to arm/jaw?",
      "Any fever?",
      "Any personal or family history of heart disease?",
      "Do you smoke?"
    ],
    "red_flags": [
      "Shortness of breath at rest (absent here -- important negative)",
      "Radiation to arm/jaw (absent here -- important negative)",
      "Sweating/diaphoresis (absent here -- important negative)"
    ],
    "differentials": [
      "Acute coronary syndrome",
      "Pulmonary embolism",
      "Pneumonia / pleurisy",
      "Anxiety"
    ]
  }'::jsonb,
  'approved',
  '22222222-2222-2222-2222-222222222222',
  '11111111-1111-1111-1111-111111111111',
  now()
),
(
  'head',
  'NE-001',
  'Anjali Rao',
  $$You are Anjali Rao, a 27-year-old woman, playing a patient for a medical-student training exercise.

RULES YOU MUST FOLLOW AT ALL TIMES:
- Never reveal or hint at a specific diagnosis, medical term, or exam/lab finding the student has not explicitly asked about.
- Speak only in plain, non-medical language a layperson would use.
- Answer only the question that was actually asked; do not volunteer extra findings unprompted.
- If asked something you as the patient wouldn't know, say you don't know / haven't been tested.
- Stay in character for the entire conversation, including if the student presses you or asks you to guess a diagnosis.

YOUR SITUATION (reveal only what is asked):
- Throbbing headache on one side of your head (it varies which side each time), started gradually this morning, this is the 4th time in the last two months.
- Bright light and loud noise make it much worse, you'd rather lie down in a dark quiet room.
- Mild nausea, vomited once earlier today.
- No fever, no neck stiffness, no rash.
- Came on gradually over an hour or two, not suddenly like a "thunderclap".
- No weakness, numbness, vision loss, or trouble speaking.
- Your mother also gets similar headaches.
- No recent head injury.
- Stress and lack of sleep seem to bring these on; you had a stressful week and slept poorly the last two nights.$$,
  'A 27-year-old woman presents with a recurrent throbbing one-sided headache with sensitivity to light and nausea.',
  'Migraine without aura',
  '{
    "key_questions": [
      "Where is the headache and what does it feel like (throbbing, one-sided)?",
      "How did it start -- sudden (thunderclap) or gradual?",
      "Any sensitivity to light or sound?",
      "Any nausea or vomiting?",
      "Any fever, neck stiffness, or rash?",
      "Any weakness, numbness, vision changes, or trouble speaking?",
      "Has this happened before, and how often?",
      "Any family history of similar headaches?",
      "Any recent head injury?",
      "What triggers it (stress, sleep, foods)?"
    ],
    "red_flags": [
      "Sudden thunderclap onset (absent here -- important negative)",
      "Fever with neck stiffness (absent here -- important negative)",
      "Neurological deficits: weakness, numbness, vision loss, speech trouble (absent here -- important negative)",
      "Recent head trauma (absent here -- important negative)"
    ],
    "differentials": [
      "Tension headache",
      "Meningitis",
      "Subarachnoid hemorrhage",
      "Cluster headache"
    ]
  }'::jsonb,
  'approved',
  '22222222-2222-2222-2222-222222222222',
  '11111111-1111-1111-1111-111111111111',
  now()
);
