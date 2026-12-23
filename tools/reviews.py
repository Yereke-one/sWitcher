"""Отзывы KazSAnDRA (IS2AI, CC BY 4.0): чтение, очистка, разбиение без повторов."""
import csv, os, re
KEEP = re.compile(r"[^A-Za-zА-Яа-яЁёӘәІіҢңҒғҮүҰұҚқӨөҺһ0-9 .,!?:;()\"'%+/-]")
def read(raw, name):
    out = []
    with open(os.path.join(raw, "sandra/x", name), encoding="utf-8-sig", newline="") as f:
        for r in csv.DictReader(f):
            t = re.sub(r"\s+", " ", KEEP.sub(" ", r["text"])).strip()
            # Длинные числа могут быть телефонами и номерами заказов: такие отзывы пропускаем целиком.
            if len(t) > 2 and not re.search(r"\d[\d ()-]{5,}\d", t): out.append(t)
    return out
def load(raw):
    norm = lambda t: re.sub(r"\W+", "", t.lower())
    test, dev, train = (read(raw, n) for n in ("10_sc_test.csv", "09_sc_valid.csv", "06_sc_train_ib.csv"))
    seen, res = set(), []
    for part in (test, dev, train):      # одинаковые отзывы остаются только в проверочной части
        out = []
        for t in part:
            k = norm(t)
            if k and k not in seen: seen.add(k); out.append(t)
        res.append(out)
    test, dev, train = res
    # tune — ещё одна настроечная часть, взятая из обучающей: в словарь она не попадает.
    return test, dev, train[:-9000], train[-9000:]
