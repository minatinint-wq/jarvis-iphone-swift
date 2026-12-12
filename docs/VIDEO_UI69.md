# Vídeos no Kaggle e sons discretos de interface — revisão 69

Peça **“Jarvis, cria um vídeo de um robô andando numa rua cyberpunk”**.
O vídeo usa Wan2.2 TI2V 5B, 1280×704, 121 quadros, 24 fps e 50 passos.
A fila é privada e permite até três pedidos; só uma geração por vez usa GPU.
Somente o texto do pedido e o renderizador são enviados. Nenhum scan da casa,
arquivo do PC ou credencial entra no notebook.

O Jarvis mostra a etapa atual. Depois de três passos da geração, exibe uma
estimativa calculada pelo tempo real por passo. A estimativa de renderização
não inclui fila, download dos pesos, decodificação nem transferência final.
Também pode perguntar **“Jarvis, quanto falta do vídeo?”**.

O pedido continua no Kaggle se o app fechar. A ponte mantém o comprovante e
confere o mesmo notebook após reconectar; um timeout nunca reenvia a geração.
O MP4 chega em partes autenticadas, com tamanho limitado e SHA-256 conferido.
Ele fica no armazenamento do app e é adicionado automaticamente ao Fotos com
permissão **Adicionar Fotos**. Se o app estiver fechado, busca ao reconectar.
O app registra cada vídeo salvo para não repetir a gravação normal na galeria.
Não há promessa de execução ilimitada em segundo plano no iOS.

São quatro efeitos gerados no ElevenLabs v3: painel/informação, comando,
confirmação e aviso. Cada arquivo tem menos de meio segundo e menos de 47 KB.
O player não muda a sessão de áudio nem o volume do iPhone. Os avisos de
detecção são limitados por categoria e tempo, nunca a cada quadro da câmera.
O reconhecimento da mão e o desenho do VR não executam o modelo de vídeo.

Teste de bancada usa uma cena fictícia de robô; resultados de geração,
estimativa e compilação devem ser registrados separadamente. A autorização do
Fotos, conforto no VR e volume subjetivo precisam de conferência no iPhone.

Validação concluída: vídeo real de 5,04 segundos, 121 quadros distintos,
H.264 e 11,8 MB. Todos os quadros decodificaram e a ponte autenticada entregou
um arquivo com o mesmo SHA-256. A geração de referência levou cerca de 2h04
do pedido até o arquivo local verificado, incluindo preparação e decodificação;
só a inferência levou 90min51s numa Tesla T4. Esse perfil prioriza qualidade.
A estimativa durante a renderização usa os passos medidos, sem prometer esse
mesmo prazo para outros pedidos. Não há fallback pago.

A compilação final passou em 338 testes nativos sem falhas. O pacote pessoal
está preparado para instalar; salvamento no Fotos, volume dos sons e conforto
no VR ainda precisam de validação no aparelho.

Fontes de implementação: [Wan2.2](https://github.com/Wan-Video/Wan2.2),
[Diffusers Wan](https://huggingface.co/docs/diffusers/en/api/pipelines/wan),
[Kaggle API](https://github.com/Kaggle/kaggle-api).
