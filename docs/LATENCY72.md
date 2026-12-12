# Revisão 72 - VR Box, tela local do PC e módulos

## Entrada no visor

Um botão `visionpro` ao lado do menu chama `setHeadset(true)` diretamente. No modo limpo, ficam só os dois botões. “Modo óculos”, “abrir modo VR” e “ativar VR Box” também são comandos locais; a rota de voz dentro do AR não depende do navegador nem de interpretação remota.

## Modulação

- “Modo Jutsu”: preserva câmera/ARKit, voz, rastreamento das duas mãos e efeitos; pausa percepção de objetos, áudio ambiente, integrações em andamento e transmissão do PC. Fecha o painel existente e mantém o pequeno HUD de selo/poder.
- “Jarvis, reset” ou “modo normal”: retorna à visão múltipla. A janela do PC pode retomar seu fluxo sem mudar de âncora. Não apaga mapas, modelos ou a casa e não envia comandos para desligar dispositivos físicos.
- Chamar outro módulo sai do Jutsu e encaminha para a função solicitada. A entrada em Jutsu e as trocas de modo têm confirmação pela voz Jarvis já configurada. Não há fala a cada articulação/selo.
- O punho fechado continua sendo a entrada da central existente no modo normal. No Jutsu, os dois punhos próximos pertencem à sequência e não abrem um menu concorrente.

Os seis selos reconhecidos continuam as adaptações da 71. As fotos de mãos entrelaçadas são referência futura, não um modelo de reconhecimento implementado.

## Transmissão do PC

A ponte pode oferecer, pelo canal já pareado e criptografado, um acesso HTTPS temporário da rede local. O iPhone aceita somente IPs privados literais, valida o certificado pelo SHA-256 recebido na conexão pareada e não segue redirecionamentos. A chave TLS fica no perfil privado do Windows; ela não entra no app/repositório. Tokens de acesso não vão para URLs, logs nem armazenamento permanente do iPhone.

O fluxo local usa JPEG binário com um quadro por vez, até 30 pedidos/s quando captura/rede permitem. Cliques e teclado usam outra conexão e têm prioridade sobre uma captura aguardando no worker. Imagens são descomprimidas fora da thread da interface. Não se acumula vídeo antigo. Falha da rede local retoma a ponte existente; comandos de resultado incerto não são repetidos. Quadros antigos e troca de resolução invalidam controles; o protocolo novo permite referência de até 750 ms, com histórico limitado, para evitar que cada novo quadro invalide um clique em trânsito.

O limite anterior de consulta era 200 ms; o caminho novo não acrescenta essa espera ao fluxo local. Isso não garante 30 FPS nem determinado ping no iPhone. Medições do worker do PC, rede, decodificação e apresentação devem ser relatadas separadamente. A transmissão é de imagem e comandos; áudio do sistema Windows e jogos estereoscópicos não foram adicionados.

## AR e mãos

- A câmera para os dois olhos é entregue antes do restante do trabalho do quadro.
- Eventos atrasados usam o ARFrame mais recente da mesma sessão; não se cria uma segunda câmera.
- Um trabalho de renderização permanece em voo até a conclusão da GPU, em vez de liberar a fila na simples submissão.
- A resolução da camada 3D adapta-se entre 65% e 90%; câmera, HUD e esqueleto conservam as dimensões de apresentação. Não há alteração dos 21 pontos medidos, limiares, pinça ou permanência do indicador.
- Estado térmico continua limitando a carga. Metas de desempenho exigem confirmação no aparelho real.

## Cantos e recuperação do quarto

A captura de oito segundos também usa triângulos classificados como parede pelo LiDAR para extrair planos medidos, quando dois ARPlaneAnchors grandes ainda não existem. Fragmentos coplanares acumulam cobertura; a seleção limitada preserva uma parede perpendicular. Piso medido, correspondência geométrica, detalhes assimétricos e rejeição de encaixes ambíguos continuam obrigatórios. Captura e ajuste pontual rodam em tarefa de utilidade, evitando ocupar a interface. Não há remapeamento contínuo ou posição inventada.

Referências: [Apple - sincronização CPU/GPU](https://developer.apple.com/documentation/metal/synchronizing-cpu-and-gpu-work), [Apple - medições Metal](https://developer.apple.com/documentation/xcode/understanding-metal-performance-hud-metrics).

## Tentativa de 0,5x

Enquadrar somente a câmera em um retângulo menor foi rejeitado: o mundo 3D, oclusão, mãos, cursor e HUD usam o mesmo viewport calibrado. Um zoom-out digital não fornece pixels além do sensor. Como o usuário autorizou manter o atual se não fosse viável, a 72 preserva a lente e a geometria 1x, sem alegar 0,5x real ou conforto validado.
