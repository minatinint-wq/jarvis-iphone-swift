# Regressão entre módulos — Vida Real

Base: revisão 46, commit `798959a552748f4173dd62d23a23d0c3c38386f9`.

Revisão 48: base verificada `aee9f782f913f6a1a23bb9cc30b66dad4ec25119`
(71 XCTest aprovados; usuário confirmou reconhecimento, relatou recuperação do
Cyberpunk parada após a primeira leitura). TEST-AR-RECOVERY-048 cobre repetição
automática; TEST-AR-CONTINUITY-048 cobre estado lembrado e projeção retida;
TEST-HAND-CROP-048 cobre indicador parcialmente enquadrado sem gesto inventado.

Propagação desta correção: WallARController → RoomForestRegistration,
SpatialArchive/ScannedRoomWall → sala/porta/cozinha, RealLifeEngine → voz/HUD,
SpatialHands/HandPoseInput → gestos/cordas/Libras. Evidência: `rg
"roomRecovery|projectionContinuity|rememberScene|setSpatialCapturePriority|partialPointer"
JarvisPhone`. Aceitação: `ios-build.yml` com `scripts/vida-real-tests.txt`
(77 casos selecionados) e `xtool-phone.yml` com `ui_only=true`, no projeto Swift,
limites de 20/25 minutos. O runner usa fixtures públicas e os testes reais do
detector; alinhamento físico e foco da câmera continuam exigindo o iPhone.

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
