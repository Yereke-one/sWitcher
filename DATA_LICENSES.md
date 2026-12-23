# Лицензии данных

Код распространяется по MIT (файл LICENSE). У данных свои лицензии.

| Файлы | Источник | Лицензия | Что изменено |
| --- | --- | --- | --- |
| `Resources/kk.txt` | [KazNERD](https://github.com/IS2AI/KazNERD), Yeshpanov и др., 2022 (обучающая часть), плюс `tools/kk_everyday.txt` | CC BY 4.0 | подсчитаны частоты слов |
| `Resources/kk.txt`, часть `Resources/ru.txt`, `testdata/kk_reviews_*.txt` | [KazSAnDRA](https://github.com/IS2AI/KazSAnDRA), Yeshpanov и Varol, 2024 | CC BY 4.0 | подсчитаны частоты слов от 3 употреблений; из отзывов для проверки убраны смайлики и отзывы с длинными номерами |
| `Resources/ru.txt`, `Resources/en.txt` | [FrequencyWords](https://github.com/hermitdave/FrequencyWords), Hermit Dave | CC BY-SA 4.0 | оставлены частые слова из букв алфавита; производные файлы тоже CC BY-SA 4.0 |
| `testdata/kk_news_test.txt`, `kk_dev.txt` | KazNERD (проверочная часть) | CC BY 4.0 | предложения собраны из слов и перемешаны |
| `testdata/kk_wiki_test.txt` | [UD Kazakh-KTB](https://github.com/UniversalDependencies/UD_Kazakh-KTB) | CC BY-SA 4.0 | взят только текст |
| `testdata/ru_*.txt` | [UD Russian-GSD](https://github.com/UniversalDependencies/UD_Russian-GSD), [UD Russian-Taiga](https://github.com/UniversalDependencies/UD_Russian-Taiga) | CC BY-SA 4.0 | взят только текст |
| `testdata/en_*.txt` | [UD English-EWT](https://github.com/UniversalDependencies/UD_English-EWT) | CC BY-SA 4.0 | взят только текст |
| `StandardLayouts.swift` | [Unicode CLDR 42](https://github.com/unicode-org/cldr/tree/release-42/keyboards) | Unicode License | таблицы раскладок Apple переведены в Swift |
