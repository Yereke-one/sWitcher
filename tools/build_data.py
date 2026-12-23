#!/usr/bin/env python3
"""Собирает частотные словари и тестовые тексты из открытых корпусов.
Запуск: python3 tools/build_data.py <папка с исходными файлами>
Обучение: KazNERD train, отзывы KazSAnDRA train, FrequencyWords. Настройка: *_dev. Проверка: *_test (в обучении не участвует)."""
import collections, os, random, re, sys
raw = sys.argv[1]; here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here)
res = os.path.join(root, "Sources/SwitcherCore/Resources"); td = os.path.join(root, "testdata")
KK = "аәбвгғдеёжзийкқлмнңоөпрстуұүфхһцчшщъыіьэюя"; RU = "абвгдеёжзийклмнопрстуфхцчшщъыьэюя"; EN = "abcdefghijklmnopqrstuvwxyz"
def p(n): return open(os.path.join(raw, n), encoding="utf-8-sig")
def iob(n):
    s = []
    for l in p(n):
        l = l.rstrip("\n")
        if not l.strip():
            if s: yield s
            s = []
        else: s.append(l.split()[0])
    if s: yield s
def write(name, c, minc, top):
    items = [(w, n) for w, n in c.most_common(top) if n >= minc]
    with open(os.path.join(res, name), "w", encoding="utf-8") as f: f.writelines(f"{w}\t{n}\n" for w, n in items)
    print(name, len(items), "слов")
c = collections.Counter()
for s in iob("kn_train_master"):
    for t in s:
        for w in re.split(r"[-–]", t.lower()):
            if w and all(x in KK for x in w) and w not in "іңғүұқөһ" and not re.fullmatch("[әіңғүұқөһ]+", w): c[w] += 1
for l in open(os.path.join(here, "kk_everyday.txt"), encoding="utf-8"):
    for w in l.split("#")[0].split(): c[w] += 25
# Разговорный казахский. Многие пишут без казахских букв («кушти» вместо «күшті»), и такие формы брать нельзя:
# программа приняла бы их за правильные и перестала восстанавливать буквы.
import reviews
news = c.copy()
FOLD = str.maketrans("әіңғүұқөһ", "аингуукох")
ru_common = {l.split()[0] for l, _ in zip(p("ru_full"), range(60000))}
_, _, train, _ = reviews.load(raw)
talk = collections.Counter()
for t in train:
    for w in re.split(r"[^а-яёәіңғүұқөһ]+", t.lower()):
        if w and not re.search(r"(.)\1\1", w): talk[w] += 1
SPECIAL = set("әіңғүұқөһ")
proper = collections.Counter()                      # форма без казахских букв → сколько раз её писали с ними
for src in (news, talk):
    for w, n in src.items():
        if SPECIAL & set(w): proper[w.translate(FOLD)] += n
added = lazy = 0
lazy_words = {}
# Обрывки вроде «ша» мешают узнавать английское if, поэтому слова короче трёх букв берём только из новостей.
for w, n in talk.items():
    if len(w) < 3 or n < 3 or w in SPECIAL or re.fullmatch("[әіңғүұқөһ]+", w): continue
    if w not in news:
        if not SPECIAL & set(w):
            if proper[w] > 0: lazy += 1; lazy_words[w] = n; continue   # «кушти»
            if w in ru_common: continue             # «приложение»
        # «кұшті», «негізи»: редкое написание рядом с гораздо более частым
        elif proper[w.translate(FOLD)] > 20 * n: lazy += 1; continue
        added += 1
    elif not SPECIAL & set(w) and proper[w] > 5 * news[w]: continue   # «ушин» случайно попало и в новости
    c[w] += n
print("из отзывов: новых слов", added, "отсеяно написаний без казахских букв", lazy)
write("kk.txt", c, 1, 10**7)
for lang, abc, top in (("ru", RU, 200000), ("en", EN, 100000)):
    c = collections.Counter()
    for l in p(lang + "_full"):
        try: w, n = l.split()
        except ValueError: continue
        for x in re.split(r"['’-]", w.lower()):
            if x and all(ch in abc for ch in x) and (len(x) < 4 or len(set(x)) > 1): c[x] += int(n)
    if lang == "ru":
        # «кушти», «жаксы» набирают в русской раскладке, поэтому и место им здесь, а не в казахском словаре.
        scale = 0.3 * sum(c.values()) / sum(talk.values())
        for w, n in lazy_words.items(): c[w] += int(n * scale)
    write(lang + ".txt", c, 5, top)
def ud(n): return [l[9:].strip() for l in p(n) if l.startswith("# text = ")]
def join(s):
    t = " ".join(s); t = re.sub(r" ([.,!?:;)»…])", r"\1", t); return re.sub(r"([(«]) ", r"\1", t)
def save(n, lines, words):
    random.Random(7).shuffle(lines); k = 0; out = []
    for l in lines:
        if k >= words: break
        out.append(l); k += len(l.split())
    open(os.path.join(td, n), "w", encoding="utf-8").write("\n".join(out) + "\n"); print(n, k, "слов")
kk_ud = ud("ud_kk_test_master")
save("kk_wiki_test.txt", kk_ud, 10**6)
save("kk_news_test.txt", [join(s) for s in iob("kn_test_master")], 20000)
save("kk_dev.txt", [join(s) for s in iob("kn_valid_master")], 20000)
save("ru_test.txt", ud("ud_ru_test_master") + ud("ud_ru_taiga_master"), 15000)
save("ru_dev.txt", ud("ud_ru_train_master"), 20000)
save("en_test.txt", ud("ud_en_test_master"), 15000)
save("en_dev.txt", ud("ud_en_train_master"), 20000)
talk_test, talk_dev, _, talk_tune = reviews.load(raw)
save("kk_reviews_test.txt", talk_test, 20000)
save("kk_reviews_dev.txt", talk_dev, 20000)
save("kk_reviews_tune.txt", talk_tune, 70000)
