# 다국어 검색 비교

같은 질문 15개를 영어와 한국어로 묻고, 같은 정답으로 채점했습니다. 목표 버전 스냅샷은 `flutter-3.27`이고, BM25는 `fma.corpus.Index`입니다. 방식 이름에 들어간 임베딩 모델은 다음과 같습니다.

- `embedding`: `BAAI/bge-small-en-v1.5`
- `minilm`: `sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2`
- `mpnet`: `sentence-transformers/paraphrase-multilingual-mpnet-base-v2`
- `gemma`: `google/embeddinggemma-300m`

`gemma+version` 열은 목표 버전 스냅샷만 임베딩한 인덱스로 계산했습니다. 그래서 필터가 없는 `gemma` 열은 없습니다.

## 영어 질문

| 방식                 | hit@1 | hit@3 | MRR@10 | 잘못된 판본@1 |
| -------------------- | ----- | ----- | ------ | ------------- |
| bm25                 | 0.27  | 0.40  | 0.35   | 0.13          |
| bm25+version         | 0.33  | 0.53  | 0.48   | 0.07          |
| embedding            | 0.07  | 0.53  | 0.30   | 0.27          |
| embedding+version    | 0.60  | 0.67  | 0.63   | 0.07          |
| minilm               | 0.00  | 0.20  | 0.13   | 0.20          |
| minilm+version       | 0.27  | 0.47  | 0.34   | 0.07          |
| mpnet                | 0.13  | 0.20  | 0.17   | 0.13          |
| mpnet+version        | 0.20  | 0.40  | 0.29   | 0.00          |
| gemma+version        | 0.40  | 0.73  | 0.55   | 0.07          |
| hybrid+version       | 0.53  | 0.73  | 0.66   | 0.07          |
| hybrid-gemma+version | 0.40  | 0.73  | 0.59   | 0.07          |

## 한국어 질문

| 방식                 | hit@1 | hit@3 | MRR@10 | 잘못된 판본@1 |
| -------------------- | ----- | ----- | ------ | ------------- |
| bm25                 | 0.07  | 0.20  | 0.15   | 0.07          |
| bm25+version         | 0.13  | 0.40  | 0.25   | 0.07          |
| embedding            | 0.00  | 0.27  | 0.10   | 0.27          |
| embedding+version    | 0.20  | 0.20  | 0.25   | 0.07          |
| minilm               | 0.07  | 0.13  | 0.10   | 0.07          |
| minilm+version       | 0.13  | 0.20  | 0.19   | 0.00          |
| mpnet                | 0.00  | 0.07  | 0.04   | 0.13          |
| mpnet+version        | 0.13  | 0.13  | 0.18   | 0.00          |
| gemma+version        | 0.33  | 0.67  | 0.51   | 0.07          |
| hybrid+version       | 0.20  | 0.40  | 0.29   | 0.07          |
| hybrid-gemma+version | 0.33  | 0.53  | 0.45   | 0.07          |

## 영어 질문별 정답 순위

`-`는 10위 안에 정답이 없음을 뜻합니다. `*`는 1위가 내용이 다른 잘못된 판본, `=`는 1위가 내용은 같지만 판본이 다른 문서임을 뜻합니다.

| 질문 | 정답 판본    | bm25 | bm25+version | embedding | embedding+version | minilm | minilm+version | mpnet | mpnet+version | gemma+version | hybrid+version | hybrid-gemma+version |
| ---- | ------------ | ---- | ------------ | --------- | ----------------- | ------ | -------------- | ----- | ------------- | ------------- | -------------- | -------------------- |
| q01  | flutter-3.27 | -    | -            | -         | -                 | -      | -              | -     | -             | 7             | -              | 3                    |
| q02  | flutter-3.27 | 2    | 2            | 7         | 1                 | -      | 2              | 1     | 1             | 1             | 1              | 1                    |
| q03  | flutter-3.27 | 1    | 1            | 3         | 1                 | -      | -              | -     | -             | 2             | 1              | 1                    |
| q04  | flutter-3.27 | -    | 5            | 2         | 1                 | -      | -              | -     | -             | 3             | 2              | 4                    |
| q05  | flutter-3.27 | -    | 5            | -         | -                 | -      | -              | -     | -             | 2             | 1              | 2                    |
| q06  | flutter-3.27 | 1    | 1            | 5         | 3                 | -      | -              | -     | -             | 1             | 1              | 1                    |
| q07  | flutter-3.27 | 5*   | 1            | 2*        | 1                 | -      | 3              | 9     | 3             | 1             | 1              | 1                    |
| q08  | flutter-3.27 | 1    | 1            | 3*        | 1                 | 2      | 1              | -     | 3             | 3             | 1              | 2                    |
| q09  | flutter-3.27 | 1    | 1            | 1         | 1                 | 8      | 3              | 1     | 1             | 1             | 1              | 1                    |
| q10  | flutter-3.27 | 7    | 2            | -         | -                 | 2=     | 1              | -     | -             | 7             | 2              | 2                    |
| q11  | flutter-3.27 | 7    | 2            | 3         | 1                 | -      | -              | -     | -             | 1             | 1              | 1                    |
| q12  | flutter-3.27 | -    | 7            | 2=        | 1                 | 2=     | 1              | 2=    | 1             | 1             | 2              | 2                    |
| q13  | latest       | 3*   | -*           | 6*        | -*                | 5*     | -*             | -     | -             | -*            | -*             | -*                   |
| q14  | flutter-3.27 | -    | -            | 2         | 1                 | 10     | 1              | -*    | 2             | 3             | 5              | 6                    |
| q15  | flutter-3.27 | -    | 5            | -         | 8                 | -      | -              | -     | 9             | -             | 5              | 7                    |

## 한국어 질문별 정답 순위

`-`는 10위 안에 정답이 없음을 뜻합니다. `*`는 1위가 내용이 다른 잘못된 판본, `=`는 1위가 내용은 같지만 판본이 다른 문서임을 뜻합니다.

| 질문 | 정답 판본    | bm25 | bm25+version | embedding | embedding+version | minilm | minilm+version | mpnet | mpnet+version | gemma+version | hybrid+version | hybrid-gemma+version |
| ---- | ------------ | ---- | ------------ | --------- | ----------------- | ------ | -------------- | ----- | ------------- | ------------- | -------------- | -------------------- |
| q01  | flutter-3.27 | -    | -            | -         | -                 | -      | -              | -     | -             | 6             | -              | 4                    |
| q02  | flutter-3.27 | 2    | 1            | -         | -                 | -      | -              | -     | 9             | 1             | -              | 1                    |
| q03  | flutter-3.27 | -    | -            | -         | -                 | -      | -              | -     | -             | 3             | -              | -                    |
| q04  | flutter-3.27 | -    | -            | -         | -                 | -      | -              | -     | -             | 4             | -              | 7                    |
| q05  | flutter-3.27 | -    | 3            | -         | 9                 | -      | -              | -     | -             | 2             | 2              | 2                    |
| q06  | flutter-3.27 | 2    | 2            | -         | 5                 | -      | -              | -     | -             | 1             | 1              | 1                    |
| q07  | flutter-3.27 | 1    | 1            | 3*        | 1                 | -      | 3              | 7*    | 1             | 1             | 1              | 1                    |
| q08  | flutter-3.27 | -    | 4            | 3*        | 1                 | 1      | 1              | -     | 4             | 3             | 2              | 3                    |
| q09  | flutter-3.27 | -    | 3            | 2*        | 1                 | -      | 6              | 2*    | 1             | 1             | 1              | 1                    |
| q10  | flutter-3.27 | -    | -            | -         | -                 | -      | 9              | -     | -             | 2             | -              | 2                    |
| q11  | flutter-3.27 | -    | 3            | -         | 8                 | -      | -              | -     | -             | 1             | 3              | 1                    |
| q12  | flutter-3.27 | -    | -            | -         | -                 | 2=     | 1              | -     | 5             | 5             | -              | -                    |
| q13  | latest       | 5*   | -*           | 3*        | -*                | -      | -              | -     | -             | -*            | -*             | -*                   |
| q14  | flutter-3.27 | -    | -            | -         | 4                 | -      | -              | -     | -             | 3             | -              | -                    |
| q15  | flutter-3.27 | -    | -            | -         | -                 | -      | 5              | -     | 6             | -             | -              | -                    |

## 질문

- q01: After upgrading Flutter from 3.24 to 3.27, my Android app now draws behind the status bar. Why did this start happening?
  - Flutter를 3.24에서 3.27로 올렸더니 안드로이드 앱 화면이 상태바 뒤까지 그려집니다. 왜 이런 일이 생기나요?
- q02: Which Android SDK does a Flutter 3.27 app target by default?
  - Flutter 3.27 앱은 기본으로 어떤 안드로이드 SDK를 타깃으로 하나요?
- q03: I pinned targetSdk to 34 in build.gradle. Will upgrading to Flutter 3.27 still make my app edge-to-edge?
  - build.gradle에서 targetSdk를 34로 고정해 뒀습니다. Flutter 3.27로 올려도 앱이 엣지 투 엣지로 바뀌나요?
- q04: How do I keep the old non edge-to-edge layout on Android 15 after moving to Flutter 3.27?
  - Flutter 3.27로 올린 뒤에도 안드로이드 15에서 예전처럼 엣지 투 엣지가 아닌 레이아웃을 유지하려면 어떻게 하나요?
- q05: Is the windowOptOutEdgeToEdgeEnforcement opt-out a permanent solution?
  - windowOptOutEdgeToEdgeEnforcement로 opt-out하는 게 영구적인 해결책인가요?
- q06: My app already calls SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge). Do I need to migrate anything for Flutter 3.27?
  - 앱에서 이미 SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)를 호출하고 있습니다. Flutter 3.27 때문에 따로 마이그레이션할 게 있나요?
- q07: My video player hides the system bars with SystemUiMode.immersiveSticky. Will that still work when the app targets Android 15?
  - 동영상 플레이어에서 SystemUiMode.immersiveSticky로 시스템 바를 숨기고 있습니다. 앱이 안드로이드 15를 타깃으로 해도 계속 동작하나요?
- q08: Does SystemUiMode.leanBack still work on Android 15 with Flutter 3.27?
  - Flutter 3.27에서 SystemUiMode.leanBack이 안드로이드 15에서도 동작하나요?
- q09: What does SystemUiMode.edgeToEdge do on Android?
  - SystemUiMode.edgeToEdge는 안드로이드에서 무슨 일을 하나요?
- q10: How do I stop my app content from being covered by the Android status bar?
  - 안드로이드 상태바가 앱 콘텐츠를 가리지 않게 하려면 어떻게 하나요?
- q11: Where should I put SafeArea in a Scaffold?
  - Scaffold에서 SafeArea는 어디에 넣어야 하나요?
- q12: Does AppBar add padding for the status bar automatically?
  - AppBar는 상태바 높이만큼 패딩을 자동으로 넣어 주나요?
- q13: I added the edge-to-edge opt-out attribute but the app is still edge-to-edge in dark mode. Which styles file do I need to change?
  - 엣지 투 엣지 opt-out 속성을 추가했는데 다크 모드에서는 여전히 엣지 투 엣지로 나옵니다. 어떤 styles 파일을 고쳐야 하나요?
- q14: My app never calls setEnabledSystemUIMode. Is it affected by the new edge-to-edge default in Flutter 3.27?
  - 앱에서 setEnabledSystemUIMode를 한 번도 호출하지 않습니다. Flutter 3.27의 새 엣지 투 엣지 기본값에 영향을 받나요?
- q15: Which SystemUiMode values stop working on Android 15 unless I opt out of edge-to-edge?
  - 엣지 투 엣지에서 opt-out하지 않으면 안드로이드 15에서 동작하지 않는 SystemUiMode 값은 무엇인가요?
