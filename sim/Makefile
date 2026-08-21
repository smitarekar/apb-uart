.PHONY: sim unit clean

RTL := ../rtl/baud_gen.v ../rtl/uart_tx.v ../rtl/uart_rx.v ../rtl/apb_uart_top.v

sim: unit
	cd .. && iverilog -o sim/apb_uart.vvp $(RTL:../%=%) tb/tb_apb_uart.v
	cd .. && vvp sim/apb_uart.vvp

unit:
	cd .. && iverilog -o sim/tb_baud_gen.vvp rtl/baud_gen.v tb/tb_baud_gen.v && vvp sim/tb_baud_gen.vvp
	cd .. && iverilog -o sim/tb_uart_tx.vvp rtl/uart_tx.v tb/tb_uart_tx.v && vvp sim/tb_uart_tx.vvp
	cd .. && iverilog -o sim/tb_uart_rx.vvp rtl/uart_rx.v tb/tb_uart_rx.v && vvp sim/tb_uart_rx.vvp

clean:
	rm -f *.vvp
