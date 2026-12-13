# Revisão 74: aquisição do quarto sem espera cega

Inclui os selos e o HUD da revisão 73, sem alterar seu modelo ou receitas.

Na aquisição do quarto, o cache começa com as malhas presentes no ARFrame
atual, até 64, priorizando as próximas da câmera. Referências removidas pelo
ARKit saem do cache. Uma nova janela observa a sessão atual; nunca importa
coordenadas de outra sessão ou apaga o arquivo de mapa.

O ciclo verifica a cada 500 ms se o quarto salvo já foi realmente recuperado
e pode encerrar a busca sem um novo ajuste geométrico. Não usa esse atalho
para calibração explicitamente forçada.

Quando precisa ajustar a geometria, tenta a partir de 2 s, e ao final da
janela de 8 s caso haja dados novos. São no máximo dois ajustes por janela;
a mesma revisão de geometria não é recalculada a cada frame. As três janelas
e o limite de tentativas foram mantidos. O tempo de processamento pode
estender a janela: não é uma promessa de relocalização em dois segundos.

A reconstrução permanece na mesma sessão durante as tentativas; não é
desligada e religada para cada comparação. A comparação roda fora da thread
principal. Ao terminar ou cancelar, a captura adicional é desligada.

Nenhum limiar geométrico foi afrouxado. Piso medido, paredes não paralelas,
apoio, erro e distinção de cantos semelhantes continuam exigidos pelo mesmo
RoomForestRegistration.fit. O HUD informa se faltam piso/canto ou se a
geometria ainda é ambígua. A câmera normal do ARKit permite a comparação;
não é preciso congelar o telefone apenas para coletar pontos no mundo.

Testes físicos ainda necessários: reabrir no quarto de pé/sentado, mostrar
piso e canto com móvel fixo, repetir em iluminação diferente. A 74 não foi
medida num iPhone nem garante reconhecimento em ambiente sem detalhes.
