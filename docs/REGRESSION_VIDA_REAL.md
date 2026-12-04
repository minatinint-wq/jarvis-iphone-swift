# Regressão entre módulos — Vida Real

Base: revisão 46, commit `798959a552748f4173dd62d23a23d0c3c38386f9`.

| Módulo alterado | Consumidores | Evidência de dependência | Aceitação |
|---|---|---|---|
| PhoneMedia/PhoneWakeListener | RemoteAssistant, áudio, Vida Real | `rg "WakeConversationWindow|wake\." JarvisPhone` | RealLifeVoiceTests + testes de mute e mídia existentes |
| RealLifeMode | RemoteAssistant, PhoneController, host AR | `rg "RealLifeMode|realLifeMode" JarvisPhone` | RealLifeVoiceTests, RealLifeCoreTests |
| SpatialHands | gestos AR, instrumentos, Libras | `rg "onSample|onLandmarks" JarvisPhone` | testes de mão/gestos anteriores + RealLifeLibrasTests |
| RealLifeEngine | HUD, ARSession, sampler, OCR | `rg "realLife\." JarvisPhone` | RealLifeCoreTests + carregamento e inferência Core ML reais |
| InstrumentPlayer | estúdio antigo, strings unificadas | `rg "InstrumentPlayer" JarvisPhone` | testes de banco/sampler e modo compartilhado |
| PhoneAction/Atalhos | Dashboard, deep links, AppIntents | `rg "PhoneAction|PhoneActionParameter" JarvisPhone` | decode de ações antigas/novas e XCTest |

Mudança externa em qualquer linha exige seus testes e os consumidores acima.
O comando de aceitação nativo é o workflow `ios-build.yml`, com identificadores
de teste registrados em `scripts/vida-real-tests.txt` no ambiente
de desenvolvimento. O workflow executa `xcodebuild ... test`, exporta o xcresult
e as capturas. O pacote físico é compilado separadamente com `xtool-phone.yml`.
Não há aprovação automática apenas porque o diff parece correto. Teste físico
de câmera, microfone, timbre, idioma e alinhamento permanece separado.
