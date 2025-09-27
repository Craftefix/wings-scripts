#!/bin/ash

# MCJars Installation Script
# Server Files: /mnt/server

PROJECT=${PROJECT:-leaf}
SERVER_JARFILE=${SERVER_JARFILE:-server.jar}

if [ -n "${DL_PATH}" ]; then
    echo -e "Using supplied download URL: ${DL_PATH}"
    DOWNLOAD_URL=`eval echo $(echo ${DL_PATH} | sed -e 's/{{/${/g' -e 's/}}/}/g')`
else
    # Check if the specified Minecraft version exists in the MCJars repository
    echo -e "Checking if version ${MINECRAFT_VERSION} exists for ${PROJECT}..."
    
    # Try to access the version directory
    VERSION_CHECK=`curl -s -o /dev/null -w "%{http_code}" https://files.mcjars.app/${PROJECT}/${MINECRAFT_VERSION}/`
    
    if [ "${VERSION_CHECK}" == "200" ]; then
        echo -e "Version ${MINECRAFT_VERSION} is valid for ${PROJECT}"
    else
        echo -e "Specified version ${MINECRAFT_VERSION} not found for ${PROJECT}. Please check available versions at https://files.mcjars.app/${PROJECT}/"
        exit 1
    fi
    
    # If BUILD_NUMBER is specified, check if it exists
    if [ -n "${BUILD_NUMBER}" ]; then
        # Get the directory listing and extract available build numbers
        BUILD_LIST=`curl -s https://files.mcjars.app/${PROJECT}/${MINECRAFT_VERSION}/ | grep -oE '[0-9]+/' | sed 's/\///g' | sort -n`
        
        if echo "${BUILD_LIST}" | grep -q "^${BUILD_NUMBER}$"; then
            echo -e "Build ${BUILD_NUMBER} is valid for version ${MINECRAFT_VERSION}"
        else
            echo -e "Build ${BUILD_NUMBER} not found for version ${MINECRAFT_VERSION}. Attempting to find latest build..."
            
            LATEST_BUILD=`echo "${BUILD_LIST}" | tail -1`
            
            if [ -n "${LATEST_BUILD}" ]; then
                echo -e "Using latest build: ${LATEST_BUILD}"
                BUILD_NUMBER=${LATEST_BUILD}
            else
                echo -e "Could not determine latest build for version ${MINECRAFT_VERSION}"
                exit 1
            fi
        fi
    else
        # Get the latest build if BUILD_NUMBER is not specified
        echo -e "BUILD_NUMBER not specified. Finding latest build for version ${MINECRAFT_VERSION}..."
        
        BUILD_LIST=`curl -s https://files.mcjars.app/${PROJECT}/${MINECRAFT_VERSION}/ | grep -oE '[0-9]+/' | sed 's/\///g' | sort -n`
        LATEST_BUILD=`echo "${BUILD_LIST}" | tail -1`
        
        if [ -n "${LATEST_BUILD}" ]; then
            echo -e "Using latest build: ${LATEST_BUILD}"
            BUILD_NUMBER=${LATEST_BUILD}
        else
            echo -e "Could not determine latest build for version ${MINECRAFT_VERSION}"
            exit 1
        fi
    fi
    
    JAR_NAME=server.jar
    echo "Version being downloaded"
    echo -e "Project: ${PROJECT}"
    echo -e "MC Version: ${MINECRAFT_VERSION}"
    echo -e "Build: ${BUILD_NUMBER}"
    echo -e "JAR Name: ${JAR_NAME}"
    
    DOWNLOAD_URL=https://files.mcjars.app/${PROJECT}/${MINECRAFT_VERSION}/${BUILD_NUMBER}/${JAR_NAME}
fi

# Change to server directory (use current directory if /mnt/server doesn't exist)
if [ -d "/mnt/server" ]; then
    cd /mnt/server
else
    echo -e "Warning: /mnt/server not found, using current directory"
fi

echo -e "Running curl -o \"${SERVER_JARFILE}\" \"${DOWNLOAD_URL}\""

if [ -f "${SERVER_JARFILE}" ]; then
    mv "${SERVER_JARFILE}" "${SERVER_JARFILE}.old"
fi

curl -o "${SERVER_JARFILE}" "${DOWNLOAD_URL}"

# Verify the download was successful
if [ ! -f "${SERVER_JARFILE}" ]; then
    echo -e "Download failed! Server jar file not found."
    exit 1
fi

# Check if the downloaded file is actually a jar file
FILE_SIZE=`stat -c%s "${SERVER_JARFILE}" 2>/dev/null || echo "0"`
if [ "${FILE_SIZE}" -lt 1000000 ]; then
    echo -e "Error: Downloaded file is too small (${FILE_SIZE} bytes). This indicates a download error."
    echo -e "The file might be an HTML error page instead of a JAR file."
    head -5 "${SERVER_JARFILE}"
    exit 1
fi

# Additional check to see if it's actually a JAR file
if ! file "${SERVER_JARFILE}" | grep -q "Java archive\|Zip archive"; then
    echo -e "Error: Downloaded file is not a valid JAR file."
    file "${SERVER_JARFILE}"
    exit 1
fi

if [ ! -f server.properties ]; then
    echo -e "Downloading MC server.properties"
    curl -o server.properties https://raw.githubusercontent.com/parkervcp/eggs/master/minecraft/java/server.properties
fi

echo -e "Installation completed successfully!"
echo -e "Downloaded: ${PROJECT} ${MINECRAFT_VERSION} build ${BUILD_NUMBER}"