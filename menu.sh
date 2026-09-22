#!/bin/bash

# Main TUI Loop
while true; do
    # 3>&1 1>&2 2>&3 captures the stderr output of whiptail into the CHOICE variable cleanly
    CHOICE=$(whiptail --title "Linux 4.9 Kernel Build System" --menu "Select an action:" 15 60 4 \
        "1" "Setup Environment" \
        "2" "Compile Kernel & Package" \
        "3" "Exit" \
        3>&1 1>&2 2>&3)

    exitstatus=$?
    
    # If the user presses Cancel or ESC, exit the loop
    if [ $exitstatus != 0 ]; then
        clear
        echo "Exiting..."
        exit 0
    fi

    # Handle the selected choice
    case $CHOICE in
        1)
            if [ -f "./setup.sh" ]; then
                # Optionally clear before running external scripts to avoid UI artifacts
                clear 
                bash ./setup.sh
                
                # Show completion message
                whiptail --title "Success" --msgbox "Setup Environment completed." 10 50
            else
                whiptail --title "Error" --msgbox "Cannot find ./setup.sh" 10 50
            fi
            ;;
        2)
            if [ -f "./build.sh" ]; then
                clear
                bash ./build.sh
                
                whiptail --title "Success" --msgbox "Kernel Compilation & Packaging completed." 10 50
            else
                whiptail --title "Error" --msgbox "Cannot find ./build.sh" 10 50
            fi
            ;;
        3)
            clear
            exit 0
            ;;
    esac
done
