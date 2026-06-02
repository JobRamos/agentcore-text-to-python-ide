#!/bin/bash

# Cleanup script for AgentCore Code Interpreter
# Removes local state and optionally tears down AWS resources

echo "🧹 Cleaning up AgentCore Code Interpreter..."
echo ""

# Parse arguments
DELETE_AWS=false
if [ "$1" = "--aws" ] || [ "$1" = "--all" ]; then
    DELETE_AWS=true
fi

# Stop running processes
echo "⏹  Stopping running processes..."
lsof -ti:8000 | xargs kill -9 2>/dev/null || true
lsof -ti:8080 | xargs kill -9 2>/dev/null || true
lsof -ti:3000 | xargs kill -9 2>/dev/null || true

# Clean up log and pid files
echo "📄 Cleaning up log files..."
rm -f backend.log frontend.log agentcore_runtime.log *.pid

# Clean up temporary files
echo "🗑  Cleaning up temporary files..."
find . -name "*.pyc" -delete 2>/dev/null
find . -name "__pycache__" -type d -exec rm -rf {} + 2>/dev/null || true
find . -name ".pytest_cache" -type d -exec rm -rf {} + 2>/dev/null || true

# Clean up frontend build files
echo "🌐 Cleaning up frontend build files..."
rm -rf frontend/build
rm -rf frontend/.eslintcache

# Clean up node_modules
echo "📦 Cleaning up node_modules..."
rm -rf frontend/node_modules

# Clean up Python virtual environment
echo "🐍 Cleaning up virtual environment..."
rm -rf venv

# Delete AWS resources if requested
if [ "$DELETE_AWS" = true ]; then
    echo ""
    echo "☁️  Tearing down AWS resources..."
    echo "------------------------------------------------------------"

    # Load .env for AWS_PROFILE and AWS_REGION before deleting it
    if [ -f .env ]; then
        export $(grep -v '^#' .env | grep -v '^$' | grep '=' | xargs)
    fi

    # Create a minimal temp venv with just boto3
    python3 -m venv /tmp/cleanup_venv
    source /tmp/cleanup_venv/bin/activate
    pip install boto3 -q

    # Delete all AWS resources using inline Python (no project dependencies needed)
    python3 -c "
import boto3, json, os, time

profile = os.getenv('AWS_PROFILE', 'default')
region = os.getenv('AWS_REGION', 'us-east-1')
session = boto3.Session(profile_name=profile, region_name=region)

# 1. Delete Runtime
runtime_id = ''
if os.path.exists('runtime_info.json'):
    with open('runtime_info.json') as f:
        runtime_id = json.load(f).get('runtime_id', '')

if runtime_id:
    print('🗑️  Deleting AgentCore Runtime...')
    try:
        client = session.client('bedrock-agentcore-control')
        client.delete_agent_runtime(agentRuntimeId=runtime_id)
        print('   ✅ Runtime deletion initiated (may take a minute)')
    except Exception as e:
        if 'ResourceNotFoundException' in str(e):
            print('   ✅ Runtime already deleted')
        else:
            print(f'   ⚠️  Runtime delete failed: {e}')

# 2. Delete Memory
memory_id = ''
if os.path.exists('memory_info.json'):
    with open('memory_info.json') as f:
        memory_id = json.load(f).get('memory_id', '')

if memory_id:
    print('🗑️  Deleting AgentCore Memory...')
    try:
        client = session.client('bedrock-agentcore-control')
        client.delete_memory(memoryId=memory_id)
        print('   ✅ Memory deletion initiated')
    except Exception as e:
        if 'ResourceNotFoundException' in str(e):
            print('   ✅ Memory already deleted')
        else:
            print(f'   ⚠️  Memory delete failed: {e}')

# 3. Delete Guardrail
guardrail_id = ''
if os.path.exists('guardrail_info.json'):
    with open('guardrail_info.json') as f:
        guardrail_id = json.load(f).get('guardrail_id', '')

if guardrail_id:
    print('🗑️  Deleting Bedrock Guardrail...')
    try:
        bedrock = session.client('bedrock', region_name=region)
        bedrock.delete_guardrail(guardrailIdentifier=guardrail_id)
        print('   ✅ Guardrail deleted')
    except Exception as e:
        if 'ResourceNotFoundException' in str(e):
            print('   ✅ Guardrail already deleted')
        else:
            print(f'   ⚠️  Guardrail delete failed: {e}')

# 4. Delete ECR Repository
print('🗑️  Deleting ECR repository...')
try:
    ecr = session.client('ecr')
    ecr.delete_repository(repositoryName='bedrock-agentcore-text-to-python-ide', force=True)
    print('   ✅ ECR repo deleted')
except Exception as e:
    if 'RepositoryNotFoundException' in str(e):
        print('   ✅ ECR repo already deleted')
    else:
        print(f'   ⚠️  ECR delete failed: {e}')

print('')
print('✅ All AWS resources cleaned up')
"

    deactivate
    rm -rf /tmp/cleanup_venv

    echo "------------------------------------------------------------"
fi

# Remove generated config files
echo "📝 Removing generated config files..."
rm -f guardrail_info.json memory_info.json runtime_info.json
rm -f .env

echo ""
echo "✅ Cleanup completed!"
echo ""
echo "To restart from scratch:"
echo "  ./start.sh"
echo ""
if [ "$DELETE_AWS" = false ]; then
    echo "To also delete AWS resources (guardrail, memory, runtime, ECR):"
    echo "  ./cleanup.sh --aws"
fi
