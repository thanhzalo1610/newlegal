#!/bin/bash

# Management script

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

show_menu() {
    echo ""
    echo "========================================="
    echo "  Legal Integrity Analytics Manager"
    echo "========================================="
    echo "1. Status"
    echo "2. Logs (real-time)"
    echo "3. Restart app"
    echo "4. Restart Nginx"
    echo "5. Backup database"
    echo "6. Update & restart"
    echo "7. Test domain"
    echo "8. Exit"
    echo "========================================="
    echo -n "Chọn (1-8): "
}

while true; do
    show_menu
    read choice
    
    case $choice in
        1)
            echo -e "${GREEN}Application:${NC}"
            sudo systemctl status legalapp --no-pager
            echo ""
            echo -e "${GREEN}Nginx:${NC}"
            sudo systemctl status nginx --no-pager
            ;;
        2)
            echo -e "${YELLOW}Logs (Ctrl+C để thoát)...${NC}"
            sudo journalctl -u legalapp -f
            ;;
        3)
            echo -e "${YELLOW}Restarting application...${NC}"
            sudo systemctl restart legalapp
            sleep 5
            sudo systemctl status legalapp --no-pager
            ;;
        4)
            echo -e "${YELLOW}Restarting Nginx...${NC}"
            sudo nginx -t && sudo systemctl restart nginx
            ;;
        5)
            BACKUP_FILE="backup_$(date +%Y%m%d_%H%M%S).sql"
            echo -e "${YELLOW}Creating backup: ${BACKUP_FILE}${NC}"
            sudo -u postgres pg_dump MobileOasis_V1 > ${BACKUP_FILE}
            echo -e "${GREEN}✓ Saved: ${BACKUP_FILE}${NC}"
            ;;
        6)
            echo -e "${YELLOW}Updating...${NC}"
            git pull origin main
            sudo systemctl restart legalapp
            echo -e "${GREEN}✓ Updated${NC}"
            ;;
        7)
            echo -e "${YELLOW}Testing domain...${NC}"
            echo ""
            echo "HTTPS:"
            curl -I https://phanmembmf.com
            echo ""
            echo "HTTP (should redirect):"
            curl -I http://phanmembmf.com
            ;;
        8)
            echo -e "${GREEN}Goodbye!${NC}"
            exit 0
            ;;
        *)
            echo -e "${RED}Invalid choice${NC}"
            ;;
    esac
    
    echo ""
    read -p "Press Enter..."
done
